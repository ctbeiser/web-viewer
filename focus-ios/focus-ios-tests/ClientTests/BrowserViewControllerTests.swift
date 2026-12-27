/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

import XCTest
import WebKit
import Onboarding
import AppShortcuts

#if FOCUS
@testable import Firefox_Focus
#else
@testable import Firefox_Klar
#endif

class BrowserViewControllerTests: XCTestCase {
    private lazy var onboardingEventsHandler = OnboardingEventsHandlerV1(
        getShownTips: {
            return []
        }, setShownTips: { _ in
        }
    )

    private lazy var themeManager = ThemeManager()

    @MainActor
    func testReattachingBrowserSessionPreservesPageAndUpdatesModalDelegate() throws {
        let session = BrowserSession()
        let firstWindow = UIWindow()
        let firstDelegate = SceneDelegate()
        session.attach(to: firstWindow, modalDelegate: firstDelegate)
        let browser = try XCTUnwrap(firstWindow.rootViewController as? BrowserViewController)
        let bar = try XCTUnwrap(findSubview(ofType: URLBar.self, in: browser.view))
        let url = try XCTUnwrap(URL(string: "https://example.com/current"))
        browser.webControllerURLDidChange(MockLegacyWebController(), url: url)
        firstWindow.rootViewController = nil

        let nextWindow = UIWindow()
        let nextDelegate = SceneDelegate()
        session.attach(to: nextWindow, modalDelegate: nextDelegate)

        XCTAssertTrue(nextWindow.rootViewController === browser)
        XCTAssertTrue(browser.modalDelegate === nextDelegate)
        XCTAssertEqual(bar.url, url)
    }

    @MainActor
    func testCompactURLBarKeepsLeadingMargin() throws {
        let browser = BrowserSession().browserViewController
        let bar = try XCTUnwrap(findSubview(ofType: URLBar.self, in: browser.view))
        bar.frame = CGRect(x: 0, y: 0, width: 390, height: 56)
        bar.isIPadRegularDimensions = false
        bar.ensureBrowsingMode()
        bar.layoutIfNeeded()

        let leading = bar.shieldIconAnchor.frame.minX - CGFloat(UIConstants.layout.shieldIconInset)
        XCTAssertGreaterThanOrEqual(leading, UIConstants.layout.urlBarMargin)
    }

    func testReviewRequestsStayDisabledAfterRepeatedLaunches() {
        let bvc = BrowserViewController(
            shortcutManager: ShortcutsManager(),
            authenticationManager: AuthenticationManager(),
            onboardingEventsHandler: onboardingEventsHandler,
            gleanUsageReportingMetricsService: GleanUsageReportingMetricsService(),
            themeManager: themeManager
        )
        let defaults = UserDefaults.standard
        let launches = UIConstants.strings.userDefaultsLaunchCountKey
        let threshold = UIConstants.strings.userDefaultsLaunchThresholdKey
        let lastReview = UIConstants.strings.userDefaultsLastReviewRequestDate
        let originalValues = [launches, threshold, lastReview].map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in originalValues {
                defaults.set(value, forKey: key)
            }
        }

        defaults.removeObject(forKey: threshold)
        defaults.removeObject(forKey: lastReview)
        for count in [1, 15, 65] {
            defaults.set(count, forKey: launches)
            bvc.requestReviewIfNecessary()
            XCTAssertNil(defaults.object(forKey: threshold))
            XCTAssertNil(defaults.object(forKey: lastReview))
        }
    }

    func testArchiveIsSubmissionURL_buildsExpectedURL() throws {
        let sourceURL = try XCTUnwrap(URL(string: "https://example.com/article?id=42&lang=en"))
        let archiveURL = try XCTUnwrap(BrowserViewController.archiveIsSubmissionURL(for: sourceURL))
        let components = try XCTUnwrap(URLComponents(url: archiveURL, resolvingAgainstBaseURL: false))

        XCTAssertEqual(components.scheme, "https")
        XCTAssertEqual(components.host, "archive.is")
        XCTAssertEqual(components.path, "/submit/")
        XCTAssertEqual(components.queryItems, [URLQueryItem(name: "url", value: sourceURL.absoluteString)])
    }

    func testWebControllerURLChangeUpdatesURLBar() throws {
        let browserViewController = BrowserViewController(
            shortcutManager: ShortcutsManager(),
            authenticationManager: AuthenticationManager(),
            onboardingEventsHandler: onboardingEventsHandler,
            gleanUsageReportingMetricsService: GleanUsageReportingMetricsService(),
            themeManager: themeManager
        )
        browserViewController.loadViewIfNeeded()

        let urlBar = try XCTUnwrap(findSubview(ofType: URLBar.self, in: browserViewController.view))
        urlBar.url = try XCTUnwrap(URL(string: "https://example.com/old"))
        let updatedURL = try XCTUnwrap(URL(string: "https://example.com/current"))

        browserViewController.webControllerURLDidChange(MockLegacyWebController(), url: updatedURL)

        XCTAssertEqual(urlBar.url, updatedURL)
    }

    func testForcedDarkModeOverrideState_reflectsAutoNightModeAndOverride() {
        XCTAssertEqual(
            BrowserViewController.forcedDarkModeOverrideState(isAppOverrideActive: false, isUserDisabled: false),
            .unavailable
        )
        XCTAssertEqual(
            BrowserViewController.forcedDarkModeOverrideState(isAppOverrideActive: true, isUserDisabled: false),
            .enabled
        )
        XCTAssertEqual(
            BrowserViewController.forcedDarkModeOverrideState(isAppOverrideActive: true, isUserDisabled: true),
            .disabled
        )
    }

    func testForcedDarkModeOverrideEnabled_requiresAutoNightModeWithoutOverride() {
        XCTAssertFalse(BrowserViewController.isForcedDarkModeOverrideEnabled(isAppOverrideActive: false, isUserDisabled: false))
        XCTAssertFalse(BrowserViewController.isForcedDarkModeOverrideEnabled(isAppOverrideActive: true, isUserDisabled: true))
        XCTAssertTrue(BrowserViewController.isForcedDarkModeOverrideEnabled(isAppOverrideActive: true, isUserDisabled: false))
    }

    func testForcedDarkModeOverrideReset_ignoresSameSiteNavigation() throws {
        let currentSite = BrowserViewController.forcedDarkModeOverrideSiteIdentifier(
            for: try XCTUnwrap(URL(string: "https://example.com/article"))
        )
        let sameSiteURL = try XCTUnwrap(URL(string: "https://www.example.com/other"))

        XCTAssertFalse(
            BrowserViewController.shouldResetForcedDarkModeOverride(currentSite: currentSite, navigatingTo: sameSiteURL)
        )
    }

    func testForcedDarkModeOverrideReset_requiresNewSite() throws {
        let currentSite = BrowserViewController.forcedDarkModeOverrideSiteIdentifier(
            for: try XCTUnwrap(URL(string: "https://example.com/article"))
        )
        let newSiteURL = try XCTUnwrap(URL(string: "https://mozilla.org/"))

        XCTAssertTrue(
            BrowserViewController.shouldResetForcedDarkModeOverride(currentSite: currentSite, navigatingTo: newSiteURL)
        )
    }

    func testPasskeyAvailabilityUserScriptDisablesWebAuthnSignals() {
        let source = PasskeyAvailabilityUserScript.source

        XCTAssertTrue(source.contains("PublicKeyCredential"))
        XCTAssertTrue(source.contains("isUserVerifyingPlatformAuthenticatorAvailable"))
        XCTAssertTrue(source.contains("isConditionalMediationAvailable"))
        XCTAssertTrue(source.contains("navigator.credentials"))
        XCTAssertTrue(source.contains("options.publicKey"))
        XCTAssertTrue(source.contains("NotSupportedError"))
    }

    func testPasskeyAvailabilityInstallsUserScriptWithoutBrowserEntitlement() {
        XCTAssertTrue(PasskeyAvailability.shouldInstallUserScript(hasBrowserPublicKeyCredentialEntitlement: false))
    }

    func testPasskeyAvailabilityDoesNotInstallUserScriptWithBrowserEntitlement() {
        XCTAssertFalse(PasskeyAvailability.shouldInstallUserScript(hasBrowserPublicKeyCredentialEntitlement: true))
    }

    func testSignedEntitlementsReaderReadsBrowserEntitlementFromCodeSignature() throws {
        let codeSignature = try makeCodeSignature(entitlements: [
            PasskeyAvailability.browserPublicKeyCredentialEntitlement: true
        ])
        let entitlements = try XCTUnwrap(SignedEntitlementsReader.entitlements(inCodeSignature: codeSignature))

        XCTAssertTrue(PasskeyAvailability.containsBrowserPublicKeyCredentialEntitlement(in: entitlements))
    }

    private func makeCodeSignature(entitlements: [String: Any]) throws -> Data {
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: entitlements,
            format: .xml,
            options: 0
        )
        let blobOffset = UInt32(20)
        let blobLength = UInt32(8 + plistData.count)

        var data = Data()
        data.appendBigEndianUInt32(0xfade0cc0)
        data.appendBigEndianUInt32(blobOffset + blobLength)
        data.appendBigEndianUInt32(1)
        data.appendBigEndianUInt32(5)
        data.appendBigEndianUInt32(blobOffset)
        data.appendBigEndianUInt32(0xfade7171)
        data.appendBigEndianUInt32(blobLength)
        data.append(plistData)
        return data
    }

    private func findSubview<T: UIView>(ofType type: T.Type, in view: UIView) -> T? {
        if let matchingView = view as? T {
            return matchingView
        }

        return view.subviews.lazy.compactMap { self.findSubview(ofType: type, in: $0) }.first
    }

    func testLegacyWebViewUsesPersistentWebsiteDataStore() {
        XCTAssertTrue(makeWebViewController().browserView.configuration.websiteDataStore.isPersistent)
    }

    func testAttachmentPolicyKeepsPDFsInline() throws {
        let controller = makeWebViewController()
        let url = try XCTUnwrap(URL(string: "https://example.com/download"))

        func policy(_ mimeType: String, _ disposition: String) throws -> WKNavigationResponsePolicy? {
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": mimeType, "Content-Disposition": disposition]
            ))
            var decision: WKNavigationResponsePolicy?
            controller.decidePolicy(for: response) { decision = $0 }
            return decision
        }

        XCTAssertEqual(try policy("application/octet-stream", "attachment; filename=report.pdf"), .allow)
        XCTAssertEqual(try policy("text/plain", "attachment; filename=report.txt"), .download)
        XCTAssertEqual(try policy("text/plain", "inline; filename=report.txt"), .allow)
        XCTAssertEqual(try policy("text/plain", "attachment-extra"), .allow)
    }

    private func makeWebViewController() -> LegacyWebViewController {
        LegacyWebViewController(
            trackingProtectionManager: TrackingProtectionManager(isTrackingEnabled: { false }),
            webMenuAction: WebMenuAction(
                openInDefaultBrowser: { _ in },
                showCopy: { _ in },
                showSharePage: { _, _, _ in },
                openLink: { _ in }
            )
        )
    }
}

private final class MockLegacyWebController: LegacyWebController {
    weak var delegate: LegacyWebControllerDelegate?
    var canGoBack = false
    var canGoForward = false

    func load(_ request: URLRequest) { }
}

private extension Data {
    mutating func appendBigEndianUInt32(_ value: UInt32) {
        append(contentsOf: [
            UInt8((value >> 24) & 0xff),
            UInt8((value >> 16) & 0xff),
            UInt8((value >> 8) & 0xff),
            UInt8(value & 0xff)
        ])
    }
}
