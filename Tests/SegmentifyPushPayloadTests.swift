import XCTest
import UserNotifications
@testable import Segmentify

final class SegmentifyPushPayloadTests: XCTestCase {

    private func fixture(_ name: String) throws -> [AnyHashable: Any] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "push-fixtures"))
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return try XCTUnwrap(object as? [AnyHashable: Any])
    }

    private func adding(_ extra: [AnyHashable: Any], to userInfo: [AnyHashable: Any]) -> [AnyHashable: Any] {
        userInfo.merging(extra) { _, new in new }
    }

    private let v2Keys: [AnyHashable: Any] = ["sgmVersion": "2", "tag": "summer-sale", "userId": "user-1"]

    func testV2AndLegacyFcmAndApnsParseIdentically() throws {
        let legacyFcm = SegmentifyPushPayload(userInfo: try fixture("legacy-ios-fcm"))
        let v2Fcm = SegmentifyPushPayload(userInfo: adding(v2Keys, to: try fixture("legacy-ios-fcm")))
        XCTAssertEqual(legacyFcm, v2Fcm.withoutV2Keys())

        let legacyApns = SegmentifyPushPayload(userInfo: try fixture("legacy-apns"))
        let v2Apns = SegmentifyPushPayload(userInfo: adding(v2Keys.merging(["message": "Up to 50% off"]) { _, new in new }, to: try fixture("legacy-apns")))
        XCTAssertEqual(legacyApns, v2Apns.withoutV2Keys())

        XCTAssertEqual(v2Fcm.sgmVersion, "2")
        XCTAssertTrue(v2Fcm.isV2)
        XCTAssertFalse(legacyFcm.isV2)
        XCTAssertEqual(v2Apns.tag, "summer-sale")
        XCTAssertEqual(v2Apns.userId, "user-1")
    }

    func testSharedV2FixtureParsesLikeItsLegacyFixture() throws {
        let legacy = SegmentifyPushPayload(userInfo: try fixture("legacy-android"))
        let v2 = SegmentifyPushPayload(userInfo: try fixture("v2-full"))

        XCTAssertTrue(v2.isV2)
        XCTAssertEqual(v2.withoutV2Keys(), legacy)
        XCTAssertEqual(v2.tag, "summer-sale")
        XCTAssertEqual(v2.userId, "user-1")
    }

    func testArrayAndStringActionsParseTheSame() throws {
        let arrayActions = SegmentifyPushPayload(userInfo: try fixture("legacy-vapid")).actions
        let stringActions = SegmentifyPushPayload(userInfo: try fixture("legacy-web-fcm")).actions

        XCTAssertEqual(arrayActions, stringActions)
        XCTAssertEqual(arrayActions, [SegmentifyPushAction(action: "action0", title: "Open", redirectUrl: "https://shop.example.com/open")])
    }

    func testBooleanValuesAreTreatedAsMissing() {
        let payload = SegmentifyPushPayload(userInfo: ["instanceId": true, "sgmVersion": 2])

        XCTAssertNil(payload.instanceId)
        XCTAssertEqual(payload.sgmVersion, "2")
    }

    func testParsesLegacyFcmKeys() throws {
        let payload = SegmentifyPushPayload(userInfo: try fixture("legacy-ios-fcm"))

        XCTAssertEqual(payload.title, "Summer sale")
        XCTAssertEqual(payload.message, "Up to 50% off")
        XCTAssertEqual(payload.image, "https://cdn.example.com/sale.png")
        XCTAssertEqual(payload.redirectUrl, "https://shop.example.com/sale")
        XCTAssertEqual(payload.deeplink, "app://sale-ios")
        XCTAssertEqual(payload.instanceId, "ins-1")
        XCTAssertEqual(payload.apiKey, "api-key")
        XCTAssertEqual(payload.dataCenterUrl, "https://dc.example.com")
        XCTAssertEqual(payload.actions, [SegmentifyPushAction(action: "action0", title: "Open", redirectUrl: "https://shop.example.com/open")])
    }

    func testMissingMessageAndTitleFallBackToApsAlert() throws {
        var userInfo = try fixture("legacy-apns")
        userInfo["title"] = nil

        let payload = SegmentifyPushPayload(userInfo: userInfo)

        XCTAssertEqual(payload.message, "Up to 50% off")
        XCTAssertEqual(payload.title, "Summer sale")
    }

    func testStringApsAlertIsTheMessage() {
        let payload = SegmentifyPushPayload(userInfo: ["aps": ["alert": "Up to 50% off"]])

        XCTAssertEqual(payload.message, "Up to 50% off")
        XCTAssertEqual(payload.title, "")
    }

    func testEmptyDeeplinkFallsBackToRedirectUrl() throws {
        let payload = SegmentifyPushPayload(userInfo: adding(["deeplink": ""], to: try fixture("legacy-ios-fcm")))

        XCTAssertNil(payload.deeplink)
        XCTAssertEqual(payload.targetUrl, "https://shop.example.com/sale")
    }

    func testDeeplinkIsTheTargetUrl() throws {
        XCTAssertEqual(SegmentifyPushPayload(userInfo: try fixture("legacy-ios-fcm")).targetUrl, "app://sale-ios")
    }

    func testUnknownKeysAreIgnored() throws {
        let userInfo = try fixture("legacy-ios-fcm")

        XCTAssertEqual(SegmentifyPushPayload(userInfo: userInfo), SegmentifyPushPayload(userInfo: adding(["futureKey": "value"], to: userInfo)))
    }

    func testMalformedActionsGiveEmptyList() throws {
        let payload = SegmentifyPushPayload(userInfo: try fixture("malformed-actions"))

        XCTAssertEqual(payload.actions, [])
        XCTAssertEqual(payload.title, "Summer sale")
    }

    func testEmptyUserInfoDoesNotCrash() throws {
        let payload = SegmentifyPushPayload(userInfo: try fixture("empty"))

        XCTAssertEqual(payload.title, "")
        XCTAssertEqual(payload.message, "")
        XCTAssertNil(payload.instanceId)
        XCTAssertNil(payload.targetUrl)
        XCTAssertEqual(payload.actions, [])
    }

    func testEmptyV2ValuesAreTreatedAsMissing() throws {
        let payload = SegmentifyPushPayload(userInfo: try fixture("v2-minimal"))

        XCTAssertNil(payload.instanceId)
        XCTAssertNil(payload.tag)
        XCTAssertNil(payload.targetUrl)
        XCTAssertEqual(payload.actions, [])
    }

    func testProviderTypeIsFirebaseForFcmAndApnsOtherwise() throws {
        let fcm = SegmentifyPushPayload(userInfo: adding(["gcm.message_id": "0:1"], to: try fixture("legacy-ios-fcm")))
        let apns = SegmentifyPushPayload(userInfo: try fixture("legacy-apns"))

        XCTAssertEqual(fcm.providerType, .FIREBASE)
        XCTAssertEqual(apns.providerType, .APNS)
    }

    func testPushInteractionUsesPayloadInstanceIdAndProviderType() throws {
        let payload = SegmentifyPushPayload(userInfo: adding(["gcm.message_id": "0:1"], to: try fixture("legacy-ios-fcm")))

        let model = try XCTUnwrap(SegmentifyManager.pushInteractionModel(payload: payload, type: .CLICK))

        XCTAssertEqual(model.type, .CLICK)
        XCTAssertEqual(model.instanceId, "ins-1")
        XCTAssertEqual(model.providerType, .FIREBASE)
    }

    func testPushInteractionWithoutInstanceIdIsNotSent() throws {
        XCTAssertNil(SegmentifyManager.pushInteractionModel(payload: SegmentifyPushPayload(userInfo: try fixture("empty")), type: .VIEW))
    }

    func testPermissionInfoEncodesSdkVersion() throws {
        let model = NotificationModel()
        model.type = .PERMISSION_INFO
        model.deviceToken = "device-token"

        let body = try XCTUnwrap(SegmentifyManager.subscriptionBody(for: model))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])

        let versionFile = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("version")
        let expected = try String(contentsOf: versionFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertNotEqual(SDKVersion.value, "unknown")
        XCTAssertEqual(json["sdkVersion"] as? String, expected)
        // Added to what is sent, not written to the app's object (SFY-28804).
        XCTAssertNil(model.sdkVersion)
    }

    func testSubscriptionBodyOfOtherTypesHasNoSdkVersion() throws {
        let model = NotificationModel()
        model.type = .VIEW
        model.sdkVersion = "stale"

        let body = try XCTUnwrap(SegmentifyManager.subscriptionBody(for: model))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])

        XCTAssertNil(json["sdkVersion"])
    }

    // MARK: SFY-24754 push action buttons

    private func body(of model: NotificationModel) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(SegmentifyManager.subscriptionBody(for: model))) as? [String: Any])
    }

    func testPermissionInfoCarriesSupportsActionsOnlyOnceTheAppSetsIt() throws {
        defer { SegmentifyManager.pushActionsEnabled = nil }
        let model = NotificationModel()
        model.type = .PERMISSION_INFO
        model.deviceToken = "device-token"

        XCTAssertNil(try body(of: model)["supportsActions"])

        SegmentifyManager.enablePushActions()
        XCTAssertEqual(try body(of: model)["supportsActions"] as? Bool, true)

        SegmentifyManager.enablePushActions(false)
        XCTAssertEqual(try body(of: model)["supportsActions"] as? Bool, false)

        SegmentifyManager.enablePushActions()
        model.type = .VIEW
        XCTAssertNil(try body(of: model)["supportsActions"])
    }

    func testPushActionContractValues() {
        XCTAssertEqual(SegmentifyPushAction.identifiers, ["action0", "action1"])
        XCTAssertEqual(SegmentifyPushPayload.categoryPrefix, "segmentify_")
        XCTAssertEqual(SegmentifyPushPayload.categories, ["segmentify_1", "segmentify_2"])
    }

    func testClickCarriesTheTappedButtonsActionId() throws {
        let payload = SegmentifyPushPayload(userInfo: ["instanceId": "psh_abc", "aps": ["category": "segmentify_2"]])
        XCTAssertEqual(payload.category, "segmentify_2")

        let button = try XCTUnwrap(SegmentifyManager.pushInteractionModel(payload: payload, type: .CLICK, actionIdentifier: "action1"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(button)) as? [String: Any])
        XCTAssertEqual(json["params"] as? [String: String], ["actionId": "action1"])

        let bodyTap = try XCTUnwrap(SegmentifyManager.pushInteractionModel(payload: payload, type: .CLICK, actionIdentifier: UNNotificationDefaultActionIdentifier))
        XCTAssertNil(bodyTap.params["actionId"])

        let view = try XCTUnwrap(SegmentifyManager.pushInteractionModel(payload: payload, type: .VIEW, actionIdentifier: "action0"))
        XCTAssertNil(view.params["actionId"])
    }

    func testAnActionOfTheAppsOwnCategoryHasNoActionId() throws {
        let appCategory = SegmentifyPushPayload(userInfo: ["instanceId": "psh_abc", "aps": ["category": "chat_reply"]])
        XCTAssertNil(try XCTUnwrap(SegmentifyManager.pushInteractionModel(payload: appCategory, type: .CLICK, actionIdentifier: "action0")).params["actionId"])

        let segmentify = SegmentifyPushPayload(userInfo: ["instanceId": "psh_abc", "aps": ["category": "segmentify_1"]])
        XCTAssertNil(try XCTUnwrap(SegmentifyManager.pushInteractionModel(payload: segmentify, type: .CLICK, actionIdentifier: "reply")).params["actionId"])
    }

    func testABodyTapGoesThroughTheOverridableHandlePushClicked() {
        let manager = RecordingPushManager()
        let payload = SegmentifyPushPayload(userInfo: ["instanceId": "psh_abc", "aps": ["category": "segmentify_2"]])

        manager.handlePushClicked(payload, actionIdentifier: UNNotificationDefaultActionIdentifier)
        XCTAssertEqual(manager.bodyTaps, 1)
        XCTAssertEqual(manager.sent.first?.params, [:])

        manager.handlePushClicked(payload, actionIdentifier: "action1")
        XCTAssertEqual(manager.bodyTaps, 1)
        XCTAssertEqual(manager.sent.count, 2)
        XCTAssertEqual(manager.sent.last?.params, ["actionId": "action1"])
    }

    func testADismissSendsNothing() {
        let manager = RecordingPushManager()
        let payload = SegmentifyPushPayload(userInfo: ["instanceId": "psh_abc", "aps": ["category": "segmentify_2"]])

        manager.handlePushClicked(payload, actionIdentifier: UNNotificationDismissActionIdentifier)
        XCTAssertEqual(manager.bodyTaps, 0)
        XCTAssertTrue(manager.sent.isEmpty)
    }

    func testActionUrlsKeepTheirPositions() {
        let payload = SegmentifyPushPayload(userInfo: [
            "actions": "[{\"title\":\"Broken\"},{\"action\":\"action1\",\"title\":\"Shop\"}]",
            "actionUrls": "[\"https://example.com/broken\",1,\"https://example.com/shop\"]"
        ])
        // The item without an `action` name keeps its place, named by its position.
        XCTAssertEqual(payload.actions.map { $0.action }, ["action0", "action1"])
        // A number is read as text, like every other payload value; nothing is skipped.
        XCTAssertEqual(payload.actionUrls, ["https://example.com/broken", "1", "https://example.com/shop"])

        XCTAssertEqual(SegmentifyPushPayload(userInfo: ["actionUrls": ["https://example.com/a", ""]]).actionUrls, ["https://example.com/a", ""])
        XCTAssertEqual(SegmentifyPushPayload(userInfo: [:]).actionUrls, [])
    }

    private func buttonPush(category: String, actions: String, actionUrls: String) -> SegmentifyPushPayload {
        SegmentifyPushPayload(userInfo: ["instanceId": "psh_abc", "aps": ["category": category], "actions": actions, "actionUrls": actionUrls])
    }

    func testButtonTargetUrlIsDeeplinkThenTrackedLinkThenRedirect() {
        let payload = buttonPush(
            category: "segmentify_2",
            actions: "[{\"action\":\"action0\",\"title\":\"View\",\"redirectUrl\":\"https://e.com/view\",\"deeplink\":\"app://view\"},{\"action\":\"action1\",\"title\":\"Shop\",\"redirectUrl\":\"https://e.com/shop\"}]",
            actionUrls: "[\"https://e.com/view?_sgm=1\",\"https://e.com/shop?_sgm=1\"]"
        )
        XCTAssertEqual(payload.buttonTargetUrl(for: "action0"), "app://view")
        XCTAssertEqual(payload.buttonTargetUrl(for: "action1"), "https://e.com/shop?_sgm=1")
        XCTAssertNil(payload.buttonTargetUrl(for: UNNotificationDefaultActionIdentifier))

        let untracked = buttonPush(category: "segmentify_1", actions: "[{\"action\":\"action0\",\"title\":\"View\",\"redirectUrl\":\"https://e.com/view\"}]", actionUrls: "[\"\"]")
        XCTAssertEqual(untracked.buttonTargetUrl(for: "action0"), "https://e.com/view")
    }

    // The backend drops an incomplete first button before it builds both lists: the push then
    // has only the panel's second button, under segmentify_1, whose single action is action0.
    func testButtonsAreFoundByPositionNotByThePanelsActionName() {
        let payload = buttonPush(
            category: "segmentify_1",
            actions: "[{\"action\":\"action1\",\"title\":\"Shop\",\"redirectUrl\":\"https://e.com/shop\"}]",
            actionUrls: "[\"https://e.com/shop?_sgm=1\"]"
        )
        XCTAssertEqual(payload.buttonTargetUrl(for: "action0"), "https://e.com/shop?_sgm=1")
        XCTAssertNil(payload.buttonTargetUrl(for: "action1"))
    }

    // gimli does not require `action`: a button without it still counts under segmentify_2.
    func testAButtonWithoutAnActionNameKeepsItsPositionAndItsLink() {
        let payload = buttonPush(
            category: "segmentify_2",
            actions: "[{\"title\":\"First\",\"redirectUrl\":\"https://e.com/first\"},{\"action\":\"action1\",\"title\":\"Second\",\"redirectUrl\":\"https://e.com/second\",\"deeplink\":\"app://second\"}]",
            actionUrls: "[\"https://e.com/first?_sgm=1\",\"https://e.com/second?_sgm=1\"]"
        )
        XCTAssertEqual(payload.buttonTargetUrl(for: "action0"), "https://e.com/first?_sgm=1")
        XCTAssertEqual(payload.buttonTargetUrl(for: "action1"), "app://second")
    }

    func testButtonTargetUrlNeedsASegmentifyCategory() {
        let payload = buttonPush(category: "chat_reply", actions: "[{\"action\":\"action0\",\"title\":\"View\",\"redirectUrl\":\"https://e.com/view\"}]", actionUrls: "[]")
        XCTAssertNil(payload.buttonTargetUrl(for: "action0"))
    }

    func testInteractionsDoNotCarrySdkVersion() {
        XCTAssertNil(SegmentifyManager.registrationSdkVersion(for: .VIEW))
        XCTAssertNil(SegmentifyManager.registrationSdkVersion(for: .CLICK))
    }
}

private extension SegmentifyPushPayload {
    func withoutV2Keys() -> SegmentifyPushPayload {
        var copy = self
        copy.sgmVersion = nil
        copy.tag = nil
        copy.userId = nil
        return copy
    }
}

private final class RecordingPushManager: SegmentifyManager {
    var bodyTaps = 0
    var sent: [NotificationModel] = []

    override func handlePushClicked(_ payload: SegmentifyPushPayload) {
        bodyTaps += 1
        super.handlePushClicked(payload)
    }

    override func sendNotificationInteraction(segmentifyObject: NotificationModel) {
        sent.append(segmentifyObject)
    }
}
