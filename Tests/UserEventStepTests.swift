import XCTest
@testable import Segmentify

/// SFY-29442: every user event reaches the backend with its own step
/// (commons UserOperationsStepValue), whichever variant of the method sends it.
final class UserEventStepTests: XCTestCase {
    private var manager: SegmentifyManager!
    private let lock = NSLock()
    private var bodies: [[String: Any]] = []
    private var originalStorage: KeychainStorage!

    override func setUp() {
        super.setUp()
        // User events store the e-mail and username; keep them out of the simulator's Keychain.
        originalStorage = SegmentifyIdentity.storage
        SegmentifyIdentity.storage = InMemoryKeychain()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
        MockURLProtocol.requestHandler = SegmentifyTestSupport.routeRequests { [unowned self] request in
            if let body = SegmentifyTestSupport.requestBody(of: request) {
                self.lock.lock()
                self.bodies.append(body)
                self.lock.unlock()
            }
            return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["statusCode": "SUCCESS", "responses": [[]]]))
        }
    }

    override func tearDown() {
        URLProtocol.unregisterClass(MockURLProtocol.self)
        MockURLProtocol.requestHandler = nil
        SegmentifyTestSupport.resetTestNetworking()
        SegmentifyIdentity.storage = originalStorage
        super.tearDown()
    }

    /// The step of the user event sent for the user with this e-mail address.
    private func step(for email: String) -> String? {
        waitUntil("the user event of \(email)") { self.userEvent(for: email) != nil }
        return userEvent(for: email)?["step"] as? String
    }

    private func userEvent(for email: String) -> [String: Any]? {
        lock.lock()
        defer { lock.unlock() }
        return bodies.first { $0["name"] as? String == "USER_OPERATIONS" && $0["email"] as? String == email }
    }

    private func user(_ email: String) -> UserModel {
        let user = UserModel()
        user.email = email
        return user
    }

    // MARK: The variants that take separate values

    func testALogoutIsSentAsSignout() {
        manager.sendUserLogout(username: "jane", email: "logout@example.com")

        XCTAssertEqual(step(for: "logout@example.com"), "signout")
    }

    func testARegistrationIsSentAsSignup() {
        manager.sendUserRegister(username: "jane", fullName: nil, email: "register@example.com", mobilePhone: nil, gender: nil, age: nil, birthdate: nil)

        XCTAssertEqual(step(for: "register@example.com"), "signup")
    }

    func testALoginIsSentAsSignin() {
        manager.sendUserLogin(username: "jane", email: "login@example.com")

        XCTAssertEqual(step(for: "login@example.com"), "signin")
    }

    func testAnUpdateIsSentAsUpdate() {
        manager.sendUserUpdate(username: "jane", fullName: nil, email: "update@example.com", mobilePhone: nil, gender: nil, age: nil, birthdate: nil, isRegistered: nil, isLogin: nil)

        XCTAssertEqual(step(for: "update@example.com"), "update")
    }

    // MARK: The variants that take a UserModel

    func testEveryModelVariantSendsItsOwnStep() {
        manager.sendUserRegister(segmentifyObject: user("model-register@example.com"))
        XCTAssertEqual(step(for: "model-register@example.com"), "signup")

        manager.sendUserLogin(segmentifyObject: user("model-login@example.com"))
        XCTAssertEqual(step(for: "model-login@example.com"), "signin")

        manager.sendUserUpdate(segmentifyObject: user("model-update@example.com"))
        XCTAssertEqual(step(for: "model-update@example.com"), "update")

        manager.sendUserLogout(segmentifyObject: user("model-logout@example.com"))
        XCTAssertEqual(step(for: "model-logout@example.com"), "signout")
    }

    // MARK: One user's details never travel with another user's event

    func testAUsersProfileIsNotCarriedOverToTheNextUsersEvent() {
        manager.sendUserUpdate(username: "first-user", fullName: "First User", email: "first@example.com", mobilePhone: "+905550000001", gender: nil, age: "30", birthdate: nil, isRegistered: true as AnyObject, isLogin: true as AnyObject)
        XCTAssertEqual(step(for: "first@example.com"), "update")
        XCTAssertEqual(userEvent(for: "first@example.com")?["fullName"] as? String, "First User")

        manager.sendUserLogin(username: nil, email: "second@example.com")
        XCTAssertEqual(step(for: "second@example.com"), "signin")

        let second = userEvent(for: "second@example.com") ?? [:]
        for field in ["fullName", "phone", "age", "externalId", "isRegistered", "isLogin"] {
            XCTAssertNil(second[field], "the first user's \(field) was sent with the second user's event")
        }
    }

    // MARK: Gender

    func testAUserEventCarriesTheUsersGender() {
        manager.sendUserUpdate(username: "jane", fullName: nil, email: "gender@example.com", mobilePhone: nil, gender: "female", age: nil, birthdate: nil, isRegistered: nil, isLogin: nil)

        XCTAssertEqual(step(for: "gender@example.com"), "update")
        XCTAssertEqual(userEvent(for: "gender@example.com")?["gender"] as? String, "female")
    }

    func testAUsersGenderIsNotSentAsTheGenderOfTheNextProduct() {
        manager.sendUserUpdate(username: "jane", fullName: nil, email: "shopper@example.com", mobilePhone: nil, gender: "female", age: nil, birthdate: nil, isRegistered: nil, isLogin: nil)
        XCTAssertEqual(step(for: "shopper@example.com"), "update")

        manager.sendProductView(productID: "unisex-1", title: "Scarf", category: ["Accessories"], price: 10, brand: nil, inStock: nil, url: "https://shop.example/scarf", image: "https://shop.example/scarf.jpg", imageXS: nil, imageS: nil, imageM: nil, imageL: nil, imageXL: nil, gender: nil, colors: nil, sizes: nil, labels: nil, noUpdate: nil, lang: nil, params: nil, region: nil) { _ in }

        waitUntil("the product view") { self.productView("unisex-1") != nil }
        XCTAssertNil(productView("unisex-1")?["gender"], "the user's gender was sent as the product's gender")
    }

    func testOneProductsDetailsAreNotSentWithTheNextProduct() {
        manager.sendProductView(productID: "first-product", title: "Red shirt", category: ["Shirts"], price: 20, brand: "Acme", inStock: nil, url: "https://shop.example/shirt", image: "https://shop.example/shirt.jpg", imageXS: "https://shop.example/shirt-xs.jpg", imageS: nil, imageM: nil, imageL: nil, imageXL: nil, gender: "male", colors: ["red"], sizes: ["M"], labels: ["new"], noUpdate: nil, lang: nil, params: nil, region: nil) { _ in }
        waitUntil("the first product view") { self.productView("first-product") != nil }
        XCTAssertEqual(productView("first-product")?["brand"] as? String, "Acme")

        manager.sendProductView(productID: "second-product", title: "Scarf", category: ["Accessories"], price: 10, brand: nil, inStock: nil, url: "https://shop.example/scarf", image: "https://shop.example/scarf.jpg", imageXS: nil, imageS: nil, imageM: nil, imageL: nil, imageXL: nil, gender: nil, colors: nil, sizes: nil, labels: nil, noUpdate: nil, lang: nil, params: nil, region: nil) { _ in }
        waitUntil("the second product view") { self.productView("second-product") != nil }

        let second = productView("second-product") ?? [:]
        for field in ["brand", "imageXS", "gender", "colors", "sizes", "labels"] {
            XCTAssertNil(second[field], "the first product's \(field) was sent with the second product")
        }
    }

    private func productView(_ productId: String) -> [String: Any]? {
        lock.lock()
        defer { lock.unlock() }
        return bodies.first { $0["name"] as? String == "PRODUCT_VIEW" && $0["productId"] as? String == productId }
    }
}
