import Foundation
import XCTest
@testable import Polyphony

final class NavigationErrorPolicyTests: XCTestCase {
    func testWebKitPolicyCancellationIsSuppressed() {
        let error = NSError(domain: "WebKitErrorDomain", code: 102)
        XCTAssertEqual(NavigationErrorPolicy.cancellation(for: error), .policy)
    }

    func testURLCancellationIsSuppressed() {
        XCTAssertEqual(
            NavigationErrorPolicy.cancellation(
                for: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
            ),
            .url
        )
        XCTAssertEqual(
            NavigationErrorPolicy.cancellation(for: URLError(.cancelled)),
            .url
        )
    }

    func testActualURLFailuresAreNotSuppressed() {
        let codes = [
            NSURLErrorTimedOut,
            NSURLErrorCannotFindHost,
            NSURLErrorCannotConnectToHost,
            NSURLErrorNotConnectedToInternet,
        ]
        for code in codes {
            let error = NSError(domain: NSURLErrorDomain, code: code)
            XCTAssertNil(
                NavigationErrorPolicy.cancellation(for: error),
                "code=\(code) must stay visible"
            )
        }
    }

    func testSameCodeInOtherDomainIsNotSuppressed() {
        XCTAssertNil(
            NavigationErrorPolicy.cancellation(
                for: NSError(domain: "ExampleErrorDomain", code: 102)
            )
        )
        XCTAssertNil(
            NavigationErrorPolicy.cancellation(
                for: NSError(domain: "ExampleErrorDomain", code: NSURLErrorCancelled)
            )
        )
    }

    func testOtherWebKitErrorIsNotSuppressed() {
        XCTAssertNil(
            NavigationErrorPolicy.cancellation(
                for: NSError(domain: "WebKitErrorDomain", code: 101)
            )
        )
    }
}
