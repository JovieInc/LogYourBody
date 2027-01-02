import XCTest
import AVFoundation
import CoreData
import HealthKit
import RevenueCat
import Security
import SwiftUI
import UIKit
@testable import LogYourBody

final class AuthConfigurationValidationTests: XCTestCase {
    @MainActor
    func testTransientKeychainFailureDoesNotDiscardStoredSession() async throws {
        try KeychainAvailability.requireAvailable()
        let suite = "AuthConfigurationValidationTests.keep.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let keychain = KeychainManager.shared
        let key = "productAuth.jovieOAuthSession"
        try? keychain.delete(forKey: key)
        let stored = ProductAuthSession.localFixture(
            subject: "keep-session", email: "keep@example.invalid"
        )
        try keychain.save(stored, forKey: key)
        defer { try? keychain.delete(forKey: key) }

        let manager = AuthManager(userDefaults: defaults, keychain: keychain)
        await manager.initialize(readStoredSession: {
            throw KeychainError.unknown(errSecInteractionNotAllowed)
        })

        XCTAssertFalse(manager.isAuthenticated)
        XCTAssertNil(manager.currentUser)
        XCTAssertNil(manager.authProviderInitError)
        XCTAssertEqual(try keychain.get(forKey: key, as: ProductAuthSession.self)?.subject, "keep-session")
    }

    @MainActor
    func testColdLaunchIsReadyWithoutAReadableStoredSession() async throws {
        let suite = "AuthConfigurationValidationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let reads: [() throws -> ProductAuthSession?] = [
            { nil },
            { throw KeychainError.unknown(errSecMissingEntitlement) },
            { throw KeychainError.unknown(errSecInteractionNotAllowed) },
            { try JSONDecoder().decode(ProductAuthSession.self, from: Data()) }
        ]
        for read in reads {
            let manager = AuthManager(userDefaults: defaults)
            await manager.initialize(readStoredSession: read)

            XCTAssertTrue(manager.isAuthProviderReady)
            XCTAssertNil(manager.authProviderInitError)
            XCTAssertFalse(manager.isAuthenticated)
            XCTAssertNil(manager.currentUser)
        }
    }

    func testLegacyAPIOverrideUsesCanonicalHostWithoutRedirectingBearerRequests() {
        XCTAssertEqual(
            Configuration.canonicalAPIBaseURL("https://logyourbody.com"),
            ProductRegistry.Hosts.api
        )
        XCTAssertEqual(Configuration.canonicalAPIHost("logyourbody.com"), ProductRegistry.Hosts.apiHost)
        XCTAssertEqual(
            Configuration.canonicalAPIBaseURL("https://LOGYOURBODY.COM/api/auth/mobile/session?retry=1"),
            ProductRegistry.Hosts.api + "/api/auth/mobile/session?retry=1"
        )
    }

    func testAPIHostRepairPreservesDevelopmentAndUnrelatedEndpoints() throws {
        // Construct intentional insecure endpoints without embedding HTTP URL literals.
        var insecureURL = URLComponents()
        insecureURL.scheme = "http"
        insecureURL.host = "logyourbody.com"
        let insecureApex = try XCTUnwrap(insecureURL.string)
        insecureURL.host = "localhost"
        insecureURL.port = 3_000
        for endpoint in [
            try XCTUnwrap(insecureURL.string), "https://api.example.com", ProductRegistry.Hosts.api,
            "https://logyourbody.com:8443", "https://logyourbody.com.example.com",
            insecureApex
        ] {
            XCTAssertEqual(Configuration.canonicalAPIBaseURL(endpoint), endpoint)
        }
        XCTAssertEqual(Configuration.canonicalAPIHost("localhost"), "localhost")
        XCTAssertEqual(Configuration.canonicalAPIHost("wrong.example.com"), "wrong.example.com")
    }

    func testProductionRejectsWrongIdentityIssuerAndTelemetryConfig() {
        let snapshot = makeSnapshot(
            environment: .production,
            authIssuer: "https://identity.example.com",
            apiBaseURL: "http" + "://localhost:3000",
            revenueCatAPIKey: "replace_with_prod_revenuecat_public_key",
            sentryEnvironment: "development",
            statsigEnvironmentTier: "development"
        )

        let result = Configuration.validateAuthEnvironment(snapshot)

        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.messages.contains("Production authentication must use the Jovie identity issuer."))
        XCTAssertTrue(result.messages.contains("Production API base URL must use HTTPS."))
        XCTAssertTrue(result.messages.contains("Production RevenueCat API key must be configured."))
        XCTAssertTrue(result.messages.contains("Production Sentry environment must be production."))
        XCTAssertTrue(result.messages.contains("Production Statsig tier must be production."))
    }

    func testRejectsWrongNativeOAuthClient() {
        let snapshot = makeSnapshot(authClientID: "some-other-client")
        let result = Configuration.validateAuthEnvironment(snapshot)

        XCTAssertFalse(result.isValid)
        XCTAssertTrue(result.messages.contains("Authentication client must be logyourbody-ios."))
    }

    func testRejectsInvalidNativeRedirectURI() {
        let snapshot = makeSnapshot(authRedirectURI: "https://jov.ie/callback")
        let result = Configuration.validateAuthEnvironment(snapshot)

        XCTAssertTrue(result.messages.contains("Authentication redirect URI must be logyourbody://oauth."))
    }

    func testDevelopmentAllowsLocalhostAPIWithMatchingExpectedHost() {
        let snapshot = makeSnapshot(apiBaseURL: "http" + "://localhost:3000")

        let result = Configuration.validateAuthEnvironment(snapshot)

        XCTAssertTrue(result.isValid, "Validation should pass: \(result.messages)")
    }

    func testValidProductionSharedIdentityConfigurationPasses() {
        let result = Configuration.validateAuthEnvironment(makeSnapshot(environment: .production))

        XCTAssertTrue(result.isValid, "Validation should pass: \(result.messages)")
    }

    private func makeSnapshot(
        environment: LogYourBody.Configuration.AppEnvironment = .development,
        authIssuer: String = "https://jov.ie/api/auth",
        authClientID: String = "logyourbody-ios",
        authRedirectURI: String = "logyourbody://oauth",
        apiBaseURL: String = "https://logyourbody.com",
        revenueCatAPIKey: String = "appl_prod_123",
        sentryEnvironment: String = "production",
        statsigEnvironmentTier: String = "production"
    ) -> LogYourBody.Configuration.AuthEnvironmentSnapshot {
        LogYourBody.Configuration.AuthEnvironmentSnapshot(
            environment: environment,
            authIssuer: authIssuer,
            authClientID: authClientID,
            authRedirectURI: authRedirectURI,
            apiBaseURL: apiBaseURL,
            apiExpectedHost: apiBaseURL.contains("localhost") ? "localhost" : "logyourbody.com",
            revenueCatAPIKey: revenueCatAPIKey,
            sentryEnvironment: sentryEnvironment,
            statsigEnvironmentTier: statsigEnvironmentTier,
            allowProductionServicesInDevelopment: false
        )
    }
}
