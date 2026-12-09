import DemoKit
import Foundation
import Segmentify

/// The only place the demo's screens call the SDK from. Every call is written
/// to `log`, so the developer drawer shows what a screen asked the SDK to do
/// and what came back. (The event playground keeps its own runner.)
enum Sdk {
    static let log = SdkLog()

    /// The SDK's HTTP requests, once `observeRequests` has been called.
    static let requests = RequestLog()

    /// Sends every HTTP request of the SDK to `requests`. The SDK reports on
    /// a background queue; the log belongs to the main thread.
    static func observeRequests() {
        SegmentifyManager.setRequestObserver { record in
            DispatchQueue.main.async {
                requests.add(
                    method: record.method,
                    url: record.url,
                    status: record.httpStatus,
                    error: record.error,
                    tookMillis: record.durationMillis,
                    requestBody: record.requestBody,
                    responseBody: record.responseBody
                )
            }
        }
    }

    /// Makes the SDK forget its user and empties both logs: the app continues as a new visitor.
    static func startOver() {
        SegmentifyManager.resetIdentity()
        log.clear()
        requests.clear()
    }

    /// A page view; `onResult` gets the recommendations for that page, or none when the call fails.
    static func pageView(_ category: String, onResult: @escaping ([RecommendationModel]) -> Void) {
        let call = log.started("Page view", detail: category)
        let page = PageModel()
        page.category = category
        page.lang = SegmentifyConfiguration.language
        page.currency = SegmentifyConfiguration.currency
        SegmentifyManager.sharedManager().sendPageView(
            segmentifyObject: page,
            callback: { recommendations in
                let products = recommendations.reduce(0) { $0 + ($1.products?.count ?? 0) }
                log.answered(call, result: "\(recommendations.count) recommendation(s), \(products) product(s)")
                onResult(recommendations)
            },
            onError: { error in
                log.failed(call, error: error.message)
                onResult([])
            }
        )
    }
}
