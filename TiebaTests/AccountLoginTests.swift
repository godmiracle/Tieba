import Foundation
import Testing
@testable import Tieba

@MainActor
@Suite(.serialized)
struct AccountLoginModelTests {
    @Test
    func absentVerifiedConfigurationStaysUnavailableWithoutPresentingAWebPage() async {
        let presenter = FakeLoginPresenter(result: .cancelled)
        let model = AccountLoginModel(presenter: presenter, store: InMemoryAccountSessionStore())

        await model.startLogin()

        #expect(model.state == .unavailable)
        #expect(presenter.presentCount == 0)
    }

    @Test
    func onlyValidatedCandidateIsPersistedAndAuthenticated() async {
        let store = InMemoryAccountSessionStore()
        let presenter = FakeLoginPresenter(result: .candidateSession(.init(materials: ["fixture": "value"])))
        let validator = FakeSessionValidator(candidateResult: .valid(.init(materials: ["fixture": "value"])))
        let model = AccountLoginModel(
            configuration: fixtureConfiguration,
            presenter: presenter,
            validator: validator,
            store: store
        )

        await model.startLogin()

        #expect(model.state == .authenticated)
        #expect(store.session != nil)
        #expect(presenter.clearCount == 0)
    }

    @Test
    func cancellationAndUnavailableCandidateClearOnlyTemporaryWebData() async {
        let store = InMemoryAccountSessionStore()
        let presenter = FakeLoginPresenter(result: .cancelled)
        let model = AccountLoginModel(
            configuration: fixtureConfiguration,
            presenter: presenter,
            store: store
        )

        await model.startLogin()
        #expect(model.state == .cancelled)
        #expect(store.session == nil)
        #expect(presenter.clearCount == 1)

        presenter.result = .candidateSession(.init(materials: ["fixture": "value"]))
        await model.startLogin()
        #expect(model.state == .unavailable)
        #expect(store.session == nil)
        #expect(presenter.clearCount == 2)
    }

    @Test
    func restoreExpiresOnlyOnExplicitRejectionAndLogoutClearsStorageAndWebData() async {
        let session = AccountSession(materials: ["fixture": "value"])
        let store = InMemoryAccountSessionStore()
        store.session = session
        let presenter = FakeLoginPresenter(result: .unavailable)
        let validator = FakeSessionValidator(restoredResult: .expired)
        let model = AccountLoginModel(
            configuration: fixtureConfiguration,
            presenter: presenter,
            validator: validator,
            store: store
        )

        await model.restore()
        #expect(model.state == .expired)
        #expect(store.session == nil)
        #expect(presenter.clearCount == 1)

        store.session = session
        validator.restoredResult = .networkFailure
        await model.restore()
        #expect(model.state == .failed)
        #expect(store.session != nil)

        await model.logout()
        #expect(model.state == .signedOut)
        #expect(store.session == nil)
        #expect(presenter.clearCount == 2)
    }

    @Test
    func initialRestoreRunsOnlyOnceButManualRestoreCanRetryAfterUnlock() async {
        let session = AccountSession(materials: ["fixture": "value"])
        let store = InMemoryAccountSessionStore()
        store.session = session
        let validator = FakeSessionValidator(restoredResult: .valid(session))
        let model = AccountLoginModel(validator: validator, store: store)

        await model.restoreIfNeeded()
        await model.restoreIfNeeded()
        #expect(model.state == .authenticated)
        #expect(validator.restoredCalls == 1)

        await model.restore()
        #expect(validator.restoredCalls == 2)
    }

    @Test
    func lockedKeychainStateDoesNotBecomeExpired() async {
        let store = InMemoryAccountSessionStore()
        store.loadError = .locked
        let model = AccountLoginModel(store: store)

        await model.restore()

        #expect(model.state == .locked)
    }

    private var fixtureConfiguration: VerifiedAccountLoginConfiguration {
        VerifiedAccountLoginConfiguration(
            officialStartURL: URL(string: "https://login.fixture.invalid")!,
            allowedHTTPSHosts: ["login.fixture.invalid"],
            allowedCookieNames: ["fixture"]
        )!
    }
}

private final class FakeLoginPresenter: AccountLoginPresenting, @unchecked Sendable {
    var result: AccountLoginPresentationResult
    private(set) var presentCount = 0
    private(set) var clearCount = 0

    init(result: AccountLoginPresentationResult) {
        self.result = result
    }

    func present(configuration: VerifiedAccountLoginConfiguration) async -> AccountLoginPresentationResult {
        presentCount += 1
        return result
    }

    func clearTemporaryData() async {
        clearCount += 1
    }
}

private final class FakeSessionValidator: AccountSessionValidating, @unchecked Sendable {
    var candidateResult: AccountSessionValidationResult
    var restoredResult: AccountSessionValidationResult
    private(set) var restoredCalls = 0

    init(
        candidateResult: AccountSessionValidationResult = .unavailable,
        restoredResult: AccountSessionValidationResult = .unavailable
    ) {
        self.candidateResult = candidateResult
        self.restoredResult = restoredResult
    }

    func validate(candidate: AccountSessionCandidate) async -> AccountSessionValidationResult {
        candidateResult
    }

    func validate(restored: AccountSession) async -> AccountSessionValidationResult {
        restoredCalls += 1
        return restoredResult
    }
}

@Suite
struct AccountWebNavigationPolicyTests {
    @Test(arguments: [
        "https://login.fixture.invalid/path",
        "https://login.fixture.invalid/redirect"
    ])
    func allowlistedHTTPSStaysInTheAccountContainer(_ rawURL: String) {
        #expect(AccountWebNavigationPolicy.decision(for: URL(string: rawURL)!, configuration: fixtureConfiguration) == .allowInCurrentWindow)
    }

    @Test(arguments: [
        "http://login.fixture.invalid/path",
        "https://example.com/path",
        "baidutieba://open"
    ])
    func nonOfficialOrExternalSchemesAreBlocked(_ rawURL: String) {
        #expect(AccountWebNavigationPolicy.decision(for: URL(string: rawURL)!, configuration: fixtureConfiguration) == .block)
    }

    private var fixtureConfiguration: VerifiedAccountLoginConfiguration {
        VerifiedAccountLoginConfiguration(
            officialStartURL: URL(string: "https://login.fixture.invalid")!,
            allowedHTTPSHosts: ["login.fixture.invalid"],
            allowedCookieNames: ["fixture"]
        )!
    }
}


@Suite
struct AnonymousReadOnlySessionTests {
    @Test
    func defaultReadOnlyClientUsesAnEphemeralNoCookieSession() {
        let configuration = URLSessionTiebaReadOnlyClient.makeAnonymousSession().configuration

        #expect(configuration.httpCookieAcceptPolicy == .never)
        #expect(!configuration.httpShouldSetCookies)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
        #expect(configuration.urlCache == nil)
    }
}
