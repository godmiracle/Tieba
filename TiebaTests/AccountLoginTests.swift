import Foundation
import Testing
import WebKit
@testable import Tieba

@MainActor
@Suite(.serialized)
struct AccountLoginModelTests {
    @Test
    func absentVerifiedConfigurationStaysUnavailableWithoutPresentingAWebPage() async {
        let presenter = FakeLoginPresenter(result: .cancelled)
        let model = AccountLoginModel(configuration: nil, presenter: presenter, validator: UnavailableAccountSessionValidator(), store: InMemoryAccountSessionStore())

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
        #expect(model.sessionGeneration == 1)
        #expect(presenter.clearCount == 0)
    }

    @Test
    func coldStartSilentlyValidatesOfficialWebCandidateWithoutPresentingLogin() async {
        let store = InMemoryAccountSessionStore()
        let candidate = AccountSessionCandidate(materials: ["fixture": "value"])
        let presenter = FakeLoginPresenter(result: .unavailable, recoveredCandidate: candidate)
        let validator = FakeSessionValidator(candidateResult: .valid(.init(materials: ["fixture": "value"])))
        let model = AccountLoginModel(configuration: fixtureConfiguration, presenter: presenter, validator: validator, store: store)

        await model.restoreIfNeeded()

        #expect(model.state == .authenticated)
        #expect(store.session != nil)
        #expect(model.sessionGeneration == 1)
        #expect(presenter.presentCount == 0)
        #expect(presenter.recoveryCount == 1)
    }

    @Test
    func coldStartWithoutOfficialWebCandidateStaysSignedOutWithoutPresentingLogin() async {
        let presenter = FakeLoginPresenter(result: .unavailable)
        let model = AccountLoginModel(configuration: fixtureConfiguration, presenter: presenter, validator: UnavailableAccountSessionValidator(), store: InMemoryAccountSessionStore())

        await model.restoreIfNeeded()

        #expect(model.state == .signedOut)
        #expect(presenter.presentCount == 0)
        #expect(presenter.recoveryCount == 1)
    }

    @Test
    func coldStartRecoveryPreservesLockedOrFailedKeychainSaveState() async {
        let candidate = AccountSessionCandidate(materials: ["fixture": "value"])
        let session = AccountSession(materials: ["fixture": "value"])
        let validator = FakeSessionValidator(candidateResult: .valid(session))

        let lockedStore = InMemoryAccountSessionStore()
        lockedStore.saveError = .locked
        let lockedModel = AccountLoginModel(configuration: fixtureConfiguration, presenter: FakeLoginPresenter(result: .unavailable, recoveredCandidate: candidate), validator: validator, store: lockedStore)
        await lockedModel.restoreIfNeeded()
        #expect(lockedModel.state == .locked)

        let failedStore = InMemoryAccountSessionStore()
        failedStore.saveError = .unavailable
        let failedModel = AccountLoginModel(configuration: fixtureConfiguration, presenter: FakeLoginPresenter(result: .unavailable, recoveredCandidate: candidate), validator: validator, store: failedStore)
        await failedModel.restoreIfNeeded()
        #expect(failedModel.state == .failed)
    }

    @Test
    func cancellationAndUnavailableCandidatePreserveOfficialWebData() async {
        let store = InMemoryAccountSessionStore()
        let presenter = FakeLoginPresenter(result: .cancelled)
        let model = AccountLoginModel(
            configuration: fixtureConfiguration,
            presenter: presenter,
            validator: UnavailableAccountSessionValidator(),
            store: store
        )

        await model.startLogin()
        #expect(model.state == .cancelled)
        #expect(store.session == nil)
        #expect(presenter.clearCount == 0)

        presenter.result = .candidateSession(.init(materials: ["fixture": "value"]))
        await model.startLogin()
        #expect(model.state == .unavailable)
        #expect(store.session == nil)
        #expect(presenter.clearCount == 0)
    }

    @Test
    func rejectedCandidatePreservesExistingValidatedSessionAndOfficialWebData() async {
        let store = InMemoryAccountSessionStore()
        let existingSession = AccountSession(materials: ["fixture": "existing"])
        store.session = existingSession
        let presenter = FakeLoginPresenter(result: .candidateSession(.init(materials: ["fixture": "value"])))
        let validator = FakeSessionValidator(candidateResult: .rejected)
        let model = AccountLoginModel(configuration: fixtureConfiguration, presenter: presenter, validator: validator, store: store)

        await model.startLogin()

        #expect(model.state == .failed)
        #expect(store.session == existingSession)
        #expect(presenter.clearCount == 0)
    }

    @Test
    func navigationFailurePreservesOfficialWebData() async {
        await assertFailedPresentation(
            result: .navigationFailed,
            expectedState: .failed
        )
    }

    @Test
    func unavailablePresentationPreservesOfficialWebData() async {
        await assertFailedPresentation(
            result: .unavailable,
            expectedState: .unavailable
        )
    }

    private func assertFailedPresentation(
        result: AccountLoginPresentationResult,
        expectedState: AccountLoginState
    ) async {
        let presenter = FakeLoginPresenter(result: result)
        let model = AccountLoginModel(
            configuration: fixtureConfiguration,
            presenter: presenter,
            validator: UnavailableAccountSessionValidator(),
            store: InMemoryAccountSessionStore()
        )

        await model.startLogin()

        #expect(model.state == expectedState)
        #expect(presenter.clearCount == 0)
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
    func rejectedRestoredSnapshotLeavesOfficialWebDataForFutureRecovery() async {
        let session = AccountSession(materials: ["fixture": "value"])
        let store = InMemoryAccountSessionStore()
        store.session = session
        let presenter = FakeLoginPresenter(result: .unavailable)
        let validator = FakeSessionValidator(restoredResult: .rejected)
        let model = AccountLoginModel(
            configuration: fixtureConfiguration,
            presenter: presenter,
            validator: validator,
            store: store
        )

        await model.restore()

        #expect(model.state == .expired)
        #expect(store.session == nil)
        #expect(presenter.clearCount == 0)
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
    func restorePersistsTheFreshlyValidatedSessionBeforeBecomingAuthenticated() async {
        let previous = AccountSession(materials: ["fixture": "previous"])
        let refreshed = AccountSession(materials: ["fixture": "refreshed"])
        let store = InMemoryAccountSessionStore()
        store.session = previous
        let validator = FakeSessionValidator(restoredResult: .valid(refreshed))
        let model = AccountLoginModel(validator: validator, store: store)

        await model.restore()

        #expect(model.state == .authenticated)
        #expect(store.session == refreshed)
    }

    @Test
    func restoreDoesNotClaimAuthenticatedWhenRefreshingTheKeychainFails() async {
        let session = AccountSession(materials: ["fixture": "value"])
        let store = InMemoryAccountSessionStore()
        store.session = session
        let validator = FakeSessionValidator(restoredResult: .valid(session))
        let model = AccountLoginModel(validator: validator, store: store)

        store.saveError = .locked
        await model.restore()
        #expect(model.state == .locked)

        store.saveError = .unavailable
        await model.restore()
        #expect(model.state == .failed)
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
    var recoveredCandidate: AccountSessionCandidate?
    private(set) var presentCount = 0
    private(set) var recoveryCount = 0
    private(set) var clearCount = 0

    init(result: AccountLoginPresentationResult, recoveredCandidate: AccountSessionCandidate? = nil) {
        self.result = result
        self.recoveredCandidate = recoveredCandidate
    }

    func present(configuration: VerifiedAccountLoginConfiguration) async -> AccountLoginPresentationResult {
        presentCount += 1
        return result
    }

    func recoverCandidate(configuration: VerifiedAccountLoginConfiguration) async -> AccountSessionCandidate? {
        recoveryCount += 1
        return recoveredCandidate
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

@MainActor
@Suite(.serialized)
struct AccountOfficialLoginPresenterTests {
    @Test
    func defaultProviderReturnsTheSameAppStoreForEachRequest() {
        let provider = DefaultAccountWebsiteDataStoreProvider()
        let first = provider.makeStore()
        let second = provider.makeStore()

        #expect(first === second)
    }

    @Test
    func validatedCandidateCompletesAndDismissesOfficialPresentationWithoutCancellation() async {
        let presenter = AccountOfficialLoginPresenter(websiteDataStoreProvider: CountingWebsiteDataStoreProvider())
        let configuration = VerifiedAccountLoginConfiguration(
            officialStartURL: URL(string: "https://login.fixture.invalid")!,
            allowedHTTPSHosts: ["login.fixture.invalid"],
            allowedCookieNames: ["fixture"]
        )!
        let task = Task { await presenter.present(configuration: configuration) }
        await Task.yield()
        #expect(presenter.isPresented)

        presenter.finish(.candidateSession(.init(materials: ["fixture": "value"])))
        let result = await task.value
        guard case .candidateSession = result else {
            Issue.record("候选会话应直接结束官方登录页")
            return
        }
        #expect(!presenter.isPresented)
    }

    @Test
    func duplicatePresentationDoesNotReplaceTheActiveContinuation() async {
        let presenter = AccountOfficialLoginPresenter(websiteDataStoreProvider: CountingWebsiteDataStoreProvider())
        let configuration = VerifiedAccountLoginConfiguration(
            officialStartURL: URL(string: "https://login.fixture.invalid")!,
            allowedHTTPSHosts: ["login.fixture.invalid"],
            allowedCookieNames: ["fixture"]
        )!

        let first = Task { await presenter.present(configuration: configuration) }
        while !presenter.isPresented { await Task.yield() }

        let second = Task { await presenter.present(configuration: configuration) }
        let secondResult = await second.value
        guard case .cancelled = secondResult else {
            Issue.record("重复展示不应覆盖已有登录 continuation")
            presenter.cancel()
            _ = await first.value
            return
        }
        #expect(presenter.isPresented)

        presenter.cancel()
        let firstResult = await first.value
        guard case .cancelled = firstResult else {
            Issue.record("原始登录流程应仍由取消安全结束")
            return
        }
    }

    @Test
    func presenterReusesInjectedStoreAcrossCancelledPresentationsWithoutNetwork() async {
        let provider = CountingWebsiteDataStoreProvider()
        let presenter = AccountOfficialLoginPresenter(websiteDataStoreProvider: provider)
        let configuration = VerifiedAccountLoginConfiguration(
            officialStartURL: URL(string: "https://login.fixture.invalid")!,
            allowedHTTPSHosts: ["login.fixture.invalid"],
            allowedCookieNames: ["fixture"]
        )!

        let first = Task { await presenter.present(configuration: configuration) }
        await Task.yield()
        #expect(provider.makeCount == 1)
        presenter.cancel()
        let firstResult = await first.value
        guard case .cancelled = firstResult else {
            Issue.record("第一次登录展示应因取消结束")
            return
        }

        let second = Task { await presenter.present(configuration: configuration) }
        await Task.yield()
        #expect(provider.makeCount == 1)
        presenter.cancel()
        let secondResult = await second.value
        guard case .cancelled = secondResult else {
            Issue.record("第二次登录展示应因取消结束")
            return
        }
    }

    @Test
    func realPresenterSilentlyRecoversOnlyStrictlyAllowedCandidateFromItsStore() async throws {
        let provider = CountingWebsiteDataStoreProvider()
        let presenter = AccountOfficialLoginPresenter(websiteDataStoreProvider: provider)
        // 直接预置 provider 持有的同一 store；recoverCandidate 自己只能索取一次。
        let cookieStore = provider.store.httpCookieStore
        for (name, value) in [("BDUSS", "fixture-bduss"), ("STOKEN", "fixture-stoken")] {
            let domain = name == "STOKEN" ? "wappass.baidu.com" : "baidu.com"
            let cookie = try #require(HTTPCookie(properties: [
                .domain: domain, .path: "/", .name: name, .value: value, .secure: "TRUE"
            ]))
            await withCheckedContinuation { continuation in cookieStore.setCookie(cookie) { continuation.resume() } }
        }

        let candidate = await presenter.recoverCandidate(configuration: .tiebaLiteProduction)

        #expect(candidate?.materials(only: [AccountSessionMaterial.bduss, AccountSessionMaterial.stoken]).count == 2)
        #expect(provider.makeCount == 1)
        #expect(!presenter.isPresented)
    }
}

@MainActor
private final class CountingWebsiteDataStoreProvider: AccountWebsiteDataStoreProviding {
    let store = WKWebsiteDataStore.nonPersistent()
    private(set) var makeCount = 0

    func makeStore() -> WKWebsiteDataStore {
        makeCount += 1
        return store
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

@MainActor
@Suite(.serialized)
struct AccountLoginCleanupTests {
    @Test
    func logoutReportsStoreRemovalFailureInsteadOfPretendingToSignOut() async {
        let store = InMemoryAccountSessionStore()
        store.removeError = .unavailable
        let model = AccountLoginModel(store: store)
        await model.logout()
        #expect(model.state == .failed)
    }

    @Test
    func failedKeychainRemovalInvalidatesGenerationButKeepsOfficialWebSession() async {
        let session = AccountSession(materials: ["fixture": "value"])
        let store = InMemoryAccountSessionStore()
        store.session = session
        let presenter = FakeLoginPresenter(result: .unavailable)
        let validator = FakeSessionValidator(restoredResult: .valid(session))
        let model = AccountLoginModel(configuration: nil, presenter: presenter, validator: validator, store: store)
        await model.restore()
        let generation = model.sessionGeneration
        store.removeError = .unavailable

        await model.logout()

        #expect(model.state == .failed)
        #expect(model.sessionGeneration > generation)
        #expect(presenter.clearCount == 0)
        #expect(throws: AuthenticatedTiebaClientError.notAuthenticated) { _ = try model.authenticatedRequestContext() }
    }

    @Test
    func logoutReportsLockedStoreInsteadOfPretendingToSignOut() async {
        let store = InMemoryAccountSessionStore()
        store.removeError = .locked
        let model = AccountLoginModel(store: store)
        await model.logout()
        #expect(model.state == .locked)
    }
}

@Suite
struct AccountCookiePolicyTests {
    private let configuration = VerifiedAccountLoginConfiguration(
        officialStartURL: URL(string: "https://login.fixture.invalid")!,
        allowedHTTPSHosts: ["login.fixture.invalid", "complete.fixture.invalid"],
        completionHTTPSHosts: ["complete.fixture.invalid"],
        allowedCookies: [AccountCookiePolicy(name: "A", domain: "fixture.invalid")!, AccountCookiePolicy(name: "B", domain: "fixture.invalid")!]
    )!

    @Test
    func incompleteCompletionKeepsTheFlowInManualVerification() {
        #expect(AccountCandidateCollector.collect([.init(name: "A", value: "one", domain: ".fixture.invalid")], configuration: configuration) == .needsUserVerification)
    }

    @Test
    func duplicateAllowedCookieIsRejectedAsAmbiguous() {
        #expect(AccountCandidateCollector.collect([.init(name: "A", value: "one", domain: "fixture.invalid"), .init(name: "A", value: "two", domain: "fixture.invalid")], configuration: configuration) == .ambiguous)
    }

    @Test
    func candidateRequiresExactPolicyDomains() {
        #expect(AccountCandidateCollector.collect([.init(name: "A", value: "one", domain: "other.invalid"), .init(name: "B", value: "two", domain: "fixture.invalid")], configuration: configuration) == .needsUserVerification)
    }

    @Test
    func emptyCookieFieldsAreRejectedWithoutCrashing() {
        #expect(!configuration.allowsCookie(name: "", domain: "fixture.invalid"))
        #expect(!configuration.allowsCookie(name: "A", domain: ""))
    }

    @Test
    func cookieNamesAndDomainsNormalizeLikeTiebaLite() {
        #expect(AccountCookiePolicy(name: " bduss ", domain: ".BAIDU.COM") == .init(name: "BDUSS", domain: "baidu.com"))

        let result = AccountCandidateCollector.collect([
            .init(name: "a", value: "fixture-a", domain: ".FIXTURE.INVALID"),
            .init(name: "b", value: "fixture-b", domain: "fixture.invalid")
        ], configuration: configuration)
        guard case let .candidate(candidate) = result else {
            Issue.record("大小写不同的允许 Cookie 应能形成候选会话")
            return
        }
        #expect(Set(candidate.allMaterials().keys) == ["A", "B"])
    }

    @Test
    func productionContractRecognizesOnlyTheTiebaLiteCompletionRoute() {
        let configuration = VerifiedAccountLoginConfiguration.tiebaLiteProduction

        #expect(configuration.isCompletionURL(URL(string: "https://tieba.baidu.com/index/tbwise/mine")!))
        #expect(configuration.isCompletionURL(URL(string: "https://tiebac.baidu.com/index/tbwise/")!))
        #expect(configuration.isCompletionURL(URL(string: "https://tiebac.baidu.com/index/tbwise")!))
        #expect(!configuration.isCompletionURL(URL(string: "https://tieba.baidu.com/f?kw=test")!))
        #expect(!configuration.isCompletionURL(URL(string: "https://tieba.baidu.com/index/tbwise-other")!))
        #expect(!configuration.isCompletionURL(URL(string: "http://tieba.baidu.com/index/tbwise/mine")!))
    }

    @Test
    func productionContractCollectsCookiesFromAnyOfficialCompletionHostPath() {
        let configuration = VerifiedAccountLoginConfiguration.tiebaLiteProduction

        #expect(configuration.isCookieCollectionURL(URL(string: "https://tieba.baidu.com/u/home")!))
        #expect(configuration.isCookieCollectionURL(URL(string: "https://tiebac.baidu.com/f?kw=test")!))
        #expect(!configuration.isCookieCollectionURL(URL(string: "https://wappass.baidu.com/passport")!))
        #expect(!configuration.isCookieCollectionURL(URL(string: "http://tieba.baidu.com/u/home")!))
        #expect(!configuration.isCookieCollectionURL(URL(string: "https://example.invalid/u/home")!))
    }

    @Test
    func productionContractAcceptsOnlyTheMinimalWhitelistedCookieDomains() {
        let configuration = VerifiedAccountLoginConfiguration.tiebaLiteProduction

        #expect(configuration.allowsCookie(name: "BDUSS", domain: ".baidu.com"))
        #expect(configuration.allowsCookie(name: "STOKEN", domain: ".wappass.baidu.com"))
        #expect(!configuration.allowsCookie(name: "STOKEN", domain: "baidu.com"))
        #expect(!configuration.allowsCookie(name: "STOKEN", domain: "tieba.baidu.com"))
        #expect(!configuration.allowsCookie(name: "BDUSS_BFESS", domain: "baidu.com"))
        #expect(!configuration.allowsCookie(name: "BDUSS", domain: "tieba.baidu.com"))
    }

    @Test
    func productionCollectorAcceptsLowercaseTiebaLiteCookieNames() {
        let result = AccountCandidateCollector.collect([
            .init(name: "bduss", value: "fixture-bduss", domain: ".baidu.com"),
            .init(name: "stoken", value: "fixture-stoken", domain: ".wappass.baidu.com")
        ], configuration: .tiebaLiteProduction)
        guard case let .candidate(candidate) = result else {
            Issue.record("生产收集器应按大小写不敏感方式识别 BDUSS/STOKEN")
            return
        }
        #expect(Set(candidate.allMaterials().keys) == [AccountSessionMaterial.bduss, AccountSessionMaterial.stoken])
    }
}

extension AccountWebNavigationPolicyTests {
    @Test
    func newWindowsAndNonDefaultHTTPSPortsAreBlocked() {
        #expect(AccountWebNavigationPolicy.decision(for: URL(string: "https://login.fixture.invalid/path")!, configuration: fixtureConfiguration, opensNewWindow: true) == .block)
        #expect(AccountWebNavigationPolicy.decision(for: URL(string: "https://login.fixture.invalid:8443/path")!, configuration: fixtureConfiguration) == .block)
        #expect(AccountWebNavigationPolicy.decision(for: URL(string: "https://login.fixture.invalid/path")!, configuration: fixtureConfiguration, isDownload: true) == .block)
    }
}

@Suite
struct AccountValidatorEncodingTests {
    @Test
    func formEncodingEscapesReservedCharacters() {
        let data = AccountOnlySessionValidator.encodedFormData(["token": "a&b=c +%"])
        #expect(String(data: data!, encoding: .utf8) == "token=a%26b%3Dc%20%2B%25")
    }

    @Test
    func acceptsNumericAndStringBusinessCodes() {
        #expect(AccountOnlySessionValidator.responseCode(from: Data(#"{"error_code":0}"#.utf8)) == 0)
        #expect(AccountOnlySessionValidator.responseCode(from: Data(#"{"error_code":"0"}"#.utf8)) == 0)
        #expect(AccountOnlySessionValidator.responseCode(from: Data(#"{"errorno":0}"#.utf8)) == 0)
        #expect(AccountOnlySessionValidator.responseCode(from: Data(#"{"errorno":"4"}"#.utf8)) == 4)
    }

    @Test
    func rejectsResponsesWithoutABusinessCode() {
        #expect(AccountOnlySessionValidator.responseCode(from: Data(#"{"status":"ok"}"#.utf8)) == nil)
    }
}

@Suite
struct AccountLoginTransportFixtureTests {
    @Test
    func requestMatchesTheTiebaLiteLoginContractWithoutUsingSharedCookies() throws {
        let request = try #require(AccountOnlySessionValidator.makeLoginRequest(materials: [
            AccountSessionMaterial.bduss: "fixture-bduss",
            AccountSessionMaterial.stoken: "fixture-stoken"
        ]))
        let httpBody = try #require(request.httpBody)
        let body = try #require(String(data: httpBody, encoding: .utf8))

        #expect(request.url == URL(string: "https://c.tieba.baidu.com/c/s/login"))
        #expect(request.httpMethod == "POST")
        #expect(request.httpShouldHandleCookies == false)
        #expect(request.value(forHTTPHeaderField: "Cookie") == "ka=open")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Tieba-iOS/11.10.8.6")
        #expect(body.contains("bdusstoken=fixture-bduss%7C"))
        #expect(body.contains("sign="))
        #expect(body.hasPrefix("_client_version=11.10.8.6&authsid=null&bdusstoken=fixture-bduss%7C&channel_id=&channel_uid=&stoken=fixture-stoken&sign="))
        #expect(request.value(forHTTPHeaderField: "client_type") == nil)
        #expect(request.value(forHTTPHeaderField: "client_user_token") == nil)
    }

    @Test
    func accountReadRequestsMatchTiebaLiteFieldContractsAndCarryTheSigner() throws {
        let context = AuthenticatedAccountRequestContext(
            userID: "42", bduss: "fixture-bduss", stoken: "fixture-stoken", tbs: "fixture-tbs"
        )
        let profileRequest = URLSessionAuthenticatedTiebaClient.makeProfileRequest(context: context)
        let profileData = try #require(profileRequest.httpBody)
        let profileBody = try #require(String(data: profileData, encoding: .utf8))
        #expect(profileRequest.url == URL(string: "https://c.tieba.baidu.com/c/u/user/profile"))
        #expect(profileRequest.httpMethod == "POST")
        #expect(profileRequest.httpShouldHandleCookies == false)
        #expect(profileRequest.value(forHTTPHeaderField: "User-Agent") == "Tieba-iOS/11.10.8.6")
        #expect(profileBody.contains("BDUSS=fixture-bduss"))
        #expect(profileBody.contains("stoken=fixture-stoken"))
        #expect(profileBody.contains("tbs=fixture-tbs"))
        #expect(profileBody.contains("uid=42"))
        #expect(profileBody.contains("_client_version=11.10.8.6"))
        #expect(profileBody.contains("sign="))

        let followedRequest = URLSessionAuthenticatedTiebaClient.makeFollowedForumsRequest(context: context, page: 2, pageSize: 30)
        let followedData = try #require(followedRequest.httpBody)
        let followedBody = try #require(String(data: followedData, encoding: .utf8))
        #expect(followedRequest.url == URL(string: "https://c.tieba.baidu.com/c/f/forum/like"))
        #expect(followedRequest.value(forHTTPHeaderField: "User-Agent") == "Tieba-iOS/12.41.7.1")
        #expect(followedBody.contains("BDUSS=fixture-bduss"))
        #expect(followedBody.contains("page_no=2"))
        #expect(followedBody.contains("page_size=30"))
        #expect(followedBody.contains("uid=42"))
        #expect(followedBody.contains("_client_version=12.41.7.1"))
        #expect(followedBody.contains("sign="))
        #expect(!followedBody.contains("stoken="))
        #expect(!followedBody.contains("tbs="))
    }

    @Test
    func favoriteRequestsMatchTiebaLiteFieldContractsAndUseTheIOSClientIdentity() throws {
        let context = AuthenticatedAccountRequestContext(
            userID: "42", bduss: "fixture-bduss", stoken: "fixture-stoken", tbs: "fixture-tbs"
        )

        let listRequest = URLSessionAuthenticatedTiebaClient.makeFavoriteThreadsRequest(context: context, offset: 30, pageSize: 30)
        #expect(listRequest.url == URL(string: "https://c.tieba.baidu.com/c/f/post/threadstore"))
        #expect(listRequest.value(forHTTPHeaderField: "User-Agent") == "Tieba-iOS/11.10.8.6")
        #expect(listRequest.value(forHTTPHeaderField: "client_user_token") == "42")
        let listFields = try formFields(from: listRequest)
        #expect(listFields["BDUSS"] == "fixture-bduss")
        #expect(listFields["rn"] == "30")
        #expect(listFields["offset"] == "30")
        #expect(listFields["_client_version"] == "11.10.8.6")
        #expect(listFields["stoken"] == "fixture-stoken")
        #expect(listFields["user_id"] == "42")
        #expect(listFields["sign"]?.isEmpty == false)

        let addRequest = URLSessionAuthenticatedTiebaClient.makeAddFavoriteRequest(context: context, threadID: 123, postID: 456)
        #expect(addRequest.url == URL(string: "https://c.tieba.baidu.com/c/c/post/addstore"))
        #expect(addRequest.value(forHTTPHeaderField: "User-Agent") == "Tieba-iOS/11.10.8.6")
        #expect(addRequest.value(forHTTPHeaderField: "client_user_token") == "42")
        let addFields = try formFields(from: addRequest)
        #expect(addFields["BDUSS"] == "fixture-bduss")
        #expect(addFields["data"] == #"[{"tid":"123","pid":"456","status":1}]"#)
        #expect(addFields["stoken"] == "fixture-stoken")
        #expect(addFields["_client_version"] == "11.10.8.6")
        #expect(addFields["sign"]?.isEmpty == false)

        let removeRequest = URLSessionAuthenticatedTiebaClient.makeRemoveFavoriteRequest(context: context, threadID: 123, forumID: 789)
        #expect(removeRequest.url == URL(string: "https://c.tieba.baidu.com/c/c/post/rmstore"))
        #expect(removeRequest.value(forHTTPHeaderField: "User-Agent") == "Tieba-iOS/11.10.8.6")
        #expect(removeRequest.value(forHTTPHeaderField: "client_user_token") == "42")
        let removeFields = try formFields(from: removeRequest)
        #expect(removeFields["BDUSS"] == "fixture-bduss")
        #expect(removeFields["tid"] == "123")
        #expect(removeFields["fid"] == "789")
        #expect(removeFields["tbs"] == "fixture-tbs")
        #expect(removeFields["stoken"] == "fixture-stoken")
        #expect(removeFields["user_id"] == "42")
        #expect(removeFields["sign"]?.isEmpty == false)
    }

    @Test
    func successFixtureRequiresAndStoresTheCompleteLoginBeanContext() {
        let result = AccountOnlySessionValidator.decodeValidatedSession(
            from: Data(#"{"error_code":"0","anti":{"tbs":"fixture-tbs"},"user":{"id":"42","name":"fixture-user","portrait":"fixture-portrait"}}"#.utf8),
            materials: [
                AccountSessionMaterial.bduss: "fixture-bduss",
                AccountSessionMaterial.stoken: "fixture-stoken"
            ],
            sourceDomains: [
                AccountSessionMaterial.bduss: "baidu.com",
                AccountSessionMaterial.stoken: "baidu.com"
            ]
        )

        guard case let .valid(session) = result else {
            Issue.record("完整 LoginBean fixture 应建立验证会话")
            return
        }
        #expect(session.authenticatedContext() == .init(userID: "42", displayName: "fixture-user", portrait: "fixture-portrait", tbs: "fixture-tbs"))
    }

    @Test
    func incompleteOrRejectedLoginFixturesNeverCreateASession() {
        let materials = [AccountSessionMaterial.bduss: "fixture-bduss", AccountSessionMaterial.stoken: "fixture-stoken"]
        let missingTBS = AccountOnlySessionValidator.decodeValidatedSession(
            from: Data(#"{"error_code":0,"anti":{},"user":{"id":"42","name":"fixture-user","portrait":"fixture-portrait"}}"#.utf8),
            materials: materials
        )
        let rejected = AccountOnlySessionValidator.decodeValidatedSession(
            from: Data(#"{"error_code":"4"}"#.utf8),
            materials: materials
        )

        guard case .rejected = missingTBS else { Issue.record("缺少 tbs 不得建立会话"); return }
        guard case .rejected = rejected else { Issue.record("非零业务码不得建立会话"); return }
    }
}

@MainActor
@Suite(.serialized)
struct AccountLoginSuccessCleanupOrderTests {
    @Test
    func validatedCandidatePersistsWithoutClearingOfficialWebData() async {
        let events = LoginEventRecorder()
        let store = RecordingSessionStore(events: events)
        let presenter = RecordingLoginPresenter(events: events, result: .candidateSession(.init(materials: ["fixture": "value"])))
        let validator = FakeSessionValidator(candidateResult: .valid(.init(materials: ["fixture": "value"])))
        let model = AccountLoginModel(configuration: VerifiedAccountLoginConfiguration(officialStartURL: URL(string: "https://login.fixture.invalid")!, allowedHTTPSHosts: ["login.fixture.invalid"], allowedCookieNames: ["fixture"])!, presenter: presenter, validator: validator, store: store)

        await model.startLogin()

        #expect(events.values == ["save"])
        #expect(model.state == .authenticated)
    }
}

@MainActor
private final class LoginEventRecorder { var values: [String] = [] }

@MainActor
private final class RecordingSessionStore: AccountSessionStoring {
    let events: LoginEventRecorder
    init(events: LoginEventRecorder) { self.events = events }
    func load() throws -> AccountSession? { nil }
    func save(_ session: AccountSession) throws { events.values.append("save") }
    func remove() throws {}
}

@MainActor
private final class RecordingLoginPresenter: AccountLoginPresenting {
    let events: LoginEventRecorder
    let result: AccountLoginPresentationResult
    init(events: LoginEventRecorder, result: AccountLoginPresentationResult) { self.events = events; self.result = result }
    func present(configuration: VerifiedAccountLoginConfiguration) async -> AccountLoginPresentationResult { result }
    func clearTemporaryData() async { events.values.append("clear") }
}

@Suite
struct AccountCookieCollectionRetryPolicyTests {
    @Test
    func retryBudgetIsBoundedAndAllowsDelayedWebKitPublication() {
        #expect(AccountCookieCollectionRetryPolicy.maxAttempts == 21)
        #expect(AccountCookieCollectionRetryPolicy.pollDelayNanoseconds == 400_000_000)
        #expect(AccountCookieCollectionRetryPolicy.maximumWaitNanoseconds == 8_000_000_000)
        #expect(AccountCookieCollectionRetryPolicy.delayNanoseconds(afterAttempt: 0) == 400_000_000)
        #expect(AccountCookieCollectionRetryPolicy.delayNanoseconds(afterAttempt: 19) == 400_000_000)
        #expect(AccountCookieCollectionRetryPolicy.delayNanoseconds(afterAttempt: 20) == nil)
        #expect(AccountCookieCollectionRetryPolicy.delayNanoseconds(afterAttempt: -1) == nil)
        #expect(AccountCookieCollectionRetryPolicy.delayNanoseconds(afterAttempt: 21) == nil)
    }

    @Test
    func sessionTokenOnlyMatchesTheSameLoginAttempt() {
        let first = AccountLoginSessionToken()
        let second = AccountLoginSessionToken()

        #expect(first != second)
        #expect(first == first)
    }
}

@Suite
struct AuthenticatedAccountDecoderTests {
    private let context = AuthenticatedAccountRequestContext(userID: "42", bduss: "fixture-bduss", stoken: "fixture-stoken", tbs: "fixture-tbs")

    @Test
    func profileDecoderUsesOnlyKnownFieldsAndPreservesMissingCounts() throws {
        let data = Data(#"{"error_code":0,"user":{"id":"42","name":"测试用户","portrait":"https://example.invalid/avatar.png","forum_num":"3"}}"#.utf8)
        let profile = try URLSessionAuthenticatedTiebaClient.decodeProfile(from: data, fallback: context)
        #expect(profile.userID == "42")
        #expect(profile.displayName == "测试用户")
        #expect(profile.forumCount == 3)
        #expect(profile.followCount == nil)
    }

    @Test
    func profileDecoderRejectsMissingOrDifferentUserID() {
        let missing = Data(#"{"error_code":0,"user":{"name":"测试用户"}}"#.utf8)
        let different = Data(#"{"error_code":0,"user":{"id":"99","name":"测试用户"}}"#.utf8)
        #expect(throws: AuthenticatedTiebaClientError.invalidResponse) {
            _ = try URLSessionAuthenticatedTiebaClient.decodeProfile(from: missing, fallback: context)
        }
        #expect(throws: AuthenticatedTiebaClientError.invalidResponse) {
            _ = try URLSessionAuthenticatedTiebaClient.decodeProfile(from: different, fallback: context)
        }
    }

    @Test
    func followedForumsDecoderDeduplicatesInStateModelInsteadOfPretendingRecommendation() throws {
        let data = Data(#"{"error_code":0,"has_more":"1","forum_list":{"non-gconforum":[{"id":"7","name":"测试吧","slogan":"简介"}]}}"#.utf8)
        let page = try URLSessionAuthenticatedTiebaClient.decodeFollowedForums(from: data, page: 1)
        #expect(page.hasMore)
        #expect(page.forums == [.init(id: 7, name: "测试吧", avatarURL: nil, slogan: "简介", levelName: nil)])
    }

    @Test
    func favoriteThreadsDecoderMapsThreadStoreItemsAndPagination() throws {
        let data = Data(#"{"error_code":0,"store_thread":[{"thread_id":"123","title":"收藏帖","forum_name":"测试吧","author":{"name_show":"作者","user_portrait":"http://example.invalid/avatar.png"},"last_time":"1700000000","mark_pid":"456","count":"8"}]}"#.utf8)
        let page = try URLSessionAuthenticatedTiebaClient.decodeFavoriteThreads(from: data, offset: 0, pageSize: 1)

        #expect(page.hasMore)
        #expect(page.threads.count == 1)
        #expect(page.threads[0].thread.id == 123)
        #expect(page.threads[0].thread.title == "收藏帖")
        #expect(page.threads[0].thread.forumName == "测试吧")
        #expect(page.threads[0].thread.authorName == "作者")
        #expect(page.threads[0].thread.replyCount == 8)
        #expect(page.threads[0].postID == 456)
        #expect(page.threads[0].thread.avatarURL == URL(string: "https://example.invalid/avatar.png"))
        #expect(page.threads[0].savedAt == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test
    func explicitAuthenticationFailureMapsToExpired() {
        let data = Data(#"{"error_code":4,"error_msg":"expired"}"#.utf8)
        #expect(throws: AuthenticatedTiebaClientError.expired) {
            _ = try URLSessionAuthenticatedTiebaClient.decodeFollowedForums(from: data, page: 1)
        }
    }

    @Test
    func messageRequestsMatchTheReplyAndMentionContracts() throws {
        let context = AuthenticatedAccountRequestContext(
            userID: "42", bduss: "fixture-bduss", stoken: "fixture-stoken", tbs: "fixture-tbs"
        )

        let replyRequest = URLSessionAuthenticatedTiebaClient.makeMessagesRequest(context: context, kind: .replies, page: 2)
        #expect(replyRequest.url == URL(string: "https://c.tieba.baidu.com/c/u/feed/replyme"))
        #expect(replyRequest.value(forHTTPHeaderField: "client_user_token") == "42")
        let replyFields = try formFields(from: replyRequest)
        #expect(replyFields["BDUSS"] == "fixture-bduss")
        #expect(replyFields["pn"] == "2")
        #expect(replyFields["stoken"] == "fixture-stoken")
        #expect(replyFields["user_id"] == "42")
        #expect(replyFields["_client_version"] == "11.10.8.6")
        #expect(replyFields["sign"]?.isEmpty == false)

        let mentionRequest = URLSessionAuthenticatedTiebaClient.makeMessagesRequest(context: context, kind: .mentions, page: 3)
        #expect(mentionRequest.url == URL(string: "https://c.tieba.baidu.com/c/u/feed/atme"))
        let mentionFields = try formFields(from: mentionRequest)
        #expect(mentionFields["pn"] == "3")
        #expect(mentionFields["sign"]?.isEmpty == false)
    }

    @Test
    func messageDecoderReadsReplyAndMentionLists() throws {
        let replyData = Data(#"{"error_code":0,"data":{"has_more":"1","reply_list":[{"id":"reply-1","thread_id":"123","post_id":"456","fname":"测试吧","title":"测试主题","content":"回复内容","replyer":{"portrait":"http://example.invalid/reply.png","name_show":"回复者"},"time":"1700000000","is_floor":1,"quote_content":"被引用内容"}]}}"#.utf8)
        let replyPage = try URLSessionAuthenticatedTiebaClient.decodeMessages(from: replyData, kind: .replies, page: 1, pageSize: 30)
        #expect(replyPage.hasMore)
        #expect(replyPage.messages.count == 1)
        #expect(replyPage.messages[0].id == "reply-1")
        #expect(replyPage.messages[0].senderName == "回复者")
        #expect(replyPage.messages[0].content == "回复内容")
        #expect(replyPage.messages[0].quotedContent == "被引用内容")
        #expect(replyPage.messages[0].threadID == 123)
        #expect(replyPage.messages[0].postID == 456)
        #expect(replyPage.messages[0].senderAvatarURL == URL(string: "https://example.invalid/reply.png"))

        let mentionData = Data(#"{"error_code":0,"data":{"has_more":0,"at_list":[{"id":"mention-1","thread_id":"789","post_id":"987","fname":"另一个吧","thread_content":{"title":"被提到的主题"},"content":"@测试用户 你好","at_user":{"name":"提及者"},"time":"1700000001"}]}}"#.utf8)
        let mentionPage = try URLSessionAuthenticatedTiebaClient.decodeMessages(from: mentionData, kind: .mentions, page: 1, pageSize: 30)
        #expect(!mentionPage.hasMore)
        #expect(mentionPage.messages[0].senderName == "提及者")
        #expect(mentionPage.messages[0].threadTitle == "被提到的主题")
        #expect(mentionPage.messages[0].threadSummary?.id == 789)
    }

    @Test
    func messageWithoutExplicitIDHasTheSameFallbackIDAcrossPages() throws {
        let data = Data(#"{"error_code":0,"data":{"has_more":0,"reply_list":[{"thread_id":"123","post_id":"456","fname":"测试吧","title":"测试主题","content":"回复内容","replyer":{"name_show":"回复者"},"time":"1700000000"}]}}"#.utf8)
        let first = try URLSessionAuthenticatedTiebaClient.decodeMessages(from: data, kind: .replies, page: 1, pageSize: 30)
        let second = try URLSessionAuthenticatedTiebaClient.decodeMessages(from: data, kind: .replies, page: 2, pageSize: 30)

        #expect(first.messages.count == 1)
        #expect(second.messages.count == 1)
        #expect(first.messages[0].id == second.messages[0].id)
    }
}

@MainActor
@Suite(.serialized)
struct AuthenticatedAccountStateModelTests {
    @Test
    func paginationDeduplicatesAndAppendFailureKeepsExistingForums() async {
        let service = FakeAuthenticatedService(
            profile: .init(userID: "42", displayName: "测试用户", portraitURL: nil, forumCount: nil, followCount: nil, fanCount: nil),
            pages: [
                1: .success(.init(page: 1, forums: [.init(id: 1, name: "甲", avatarURL: nil, slogan: nil, levelName: nil)], hasMore: true)),
                2: .failure(AuthenticatedFixtureError.offline)
            ]
        )
        let model = FollowedForumsModel(service: service, onExpired: {})
        await model.reload(generation: 1)
        await model.loadMore(generation: 1)
        #expect(model.forums.map { $0.id } == [Int64(1)])
        #expect(model.appendError != nil)
        #expect(model.state == FeedLoadState.loaded)
    }

    @Test
    func expiredResponseClearsProfileAndRunsOwnerCleanup() async {
        let service = FakeAuthenticatedService(profile: .init(userID: "42", displayName: "测试用户", portraitURL: nil, forumCount: nil, followCount: nil, fanCount: nil), profileError: AuthenticatedTiebaClientError.expired)
        var expired = false
        let model = AuthenticatedProfileModel(service: service, onExpired: { expired = true })
        await model.reload(generation: 1)
        #expect(model.profile == nil)
        #expect(model.state == .idle)
        #expect(expired)
    }

    @Test
    func profileResultAfterClearOrAccountSwitchNeverWritesBack() async {
        let service = DeferredAuthenticatedService()
        var activeGeneration = 1
        let model = AuthenticatedProfileModel(service: service, onExpired: {}, isAccountGenerationCurrent: { $0 == activeGeneration })
        let first = Task { await model.reload(generation: 1) }
        await service.waitForProfileRequest()
        activeGeneration = 2
        let second = Task { await model.reload(generation: 2) }
        await service.waitForProfileRequest()

        await service.succeedNextProfile(.init(userID: "old", displayName: "旧账户", portraitURL: nil, forumCount: nil, followCount: nil, fanCount: nil))
        await Task.yield()
        #expect(model.profile == nil)
        await service.succeedNextProfile(.init(userID: "new", displayName: "新账户", portraitURL: nil, forumCount: nil, followCount: nil, fanCount: nil))
        _ = await (first.value, second.value)
        #expect(model.profile?.userID == "new")
    }

    @Test
    func followedForumsResultAfterClearNeverWritesBack() async {
        let service = DeferredAuthenticatedService()
        let model = FollowedForumsModel(service: service, onExpired: {})
        let request = Task { await model.reload(generation: 1) }
        await service.waitForForumsRequest()
        model.clear()
        await service.succeedNextForums(.init(page: 1, forums: [.init(id: 1, name: "旧吧", avatarURL: nil, slogan: nil, levelName: nil)], hasMore: false))
        _ = await request.value
        #expect(model.forums.isEmpty)
        #expect(model.state == .idle)
    }

    @Test
    func favoriteStateChangesOnlyAfterTheServerMutationSucceeds() async {
        let thread = ThreadSummary(
            id: 123,
            forumName: "测试吧",
            forumID: 7,
            title: "收藏测试帖",
            summary: "摘要",
            authorName: "作者",
            avatarURL: nil,
            replyCount: 1,
            agreeCount: 0,
            createdAt: .now
        )

        let addModel = AuthenticatedFavoritesModel(
            service: FavoriteMutationService(),
            onExpired: {}
        )
        await addModel.reload(generation: 1)
        #expect(addModel.state == .empty)
        let addError = await addModel.toggle(thread: thread, postID: 456, generation: 1)
        #expect(addError == nil)
        #expect(addModel.isFavorite(thread))

        let existing = AuthenticatedFavoriteThread(thread: thread, postID: 456, savedAt: .now)
        let failedRemoveModel = AuthenticatedFavoritesModel(
            service: FavoriteMutationService(initial: existing, removeError: AuthenticatedFixtureError.offline),
            onExpired: {}
        )
        await failedRemoveModel.reload(generation: 1)
        let error = await failedRemoveModel.toggle(thread: thread, postID: 456, generation: 1)
        #expect(error != nil)
        #expect(failedRemoveModel.isFavorite(thread))
    }
}

@MainActor
@Suite(.serialized)
struct AuthenticatedMessagesStateModelTests {
    @Test
    func replyAndMentionFeedsLoadIndependentlyAndPaginate() async {
        let firstReply = makeAuthenticatedMessage(id: "reply-1", content: "第一页回复")
        let secondReply = makeAuthenticatedMessage(id: "reply-2", content: "第二页回复")
        let mention = makeAuthenticatedMessage(id: "mention-1", content: "提到我的内容")
        let service = MessageFixtureService(pages: [
            .replies: [
                1: .init(page: 1, messages: [firstReply], hasMore: true),
                2: .init(page: 2, messages: [secondReply], hasMore: false)
            ],
            .mentions: [
                1: .init(page: 1, messages: [mention], hasMore: false)
            ]
        ])
        let model = AuthenticatedMessagesModel(service: service, onExpired: {})

        await model.loadIfNeeded(kind: .replies, generation: 1)
        #expect(model.items(for: .replies).map(\.id) == ["reply-1"])
        await model.loadMore(kind: .replies, generation: 1)
        #expect(model.items(for: .replies).map(\.id) == ["reply-1", "reply-2"])

        await model.loadIfNeeded(kind: .mentions, generation: 1)
        #expect(model.items(for: .mentions).map(\.id) == ["mention-1"])
        #expect(service.requests == [
            .init(kind: .replies, page: 1),
            .init(kind: .replies, page: 2),
            .init(kind: .mentions, page: 1)
        ])
    }
}

@MainActor
private final class DeferredAuthenticatedService: AuthenticatedTiebaServing {
    private var profileStartWaiters: [CheckedContinuation<Void, Never>] = []
    private var forumStartWaiters: [CheckedContinuation<Void, Never>] = []
    private var profileResults: [CheckedContinuation<AuthenticatedProfileSummary, Error>] = []
    private var forumResults: [CheckedContinuation<FollowedForumsPage, Error>] = []
    private var startedProfiles = 0
    private var startedForums = 0

    func fetchCurrentProfile() async throws -> AuthenticatedProfileSummary {
        startedProfiles += 1
        notifyProfileStart()
        return try await withCheckedThrowingContinuation { profileResults.append($0) }
    }

    func fetchFollowedForums(page: Int, pageSize: Int) async throws -> FollowedForumsPage {
        startedForums += 1
        notifyForumStart()
        return try await withCheckedThrowingContinuation { forumResults.append($0) }
    }

    func waitForProfileRequest() async {
        if startedProfiles > 0 { startedProfiles -= 1; return }
        await withCheckedContinuation { profileStartWaiters.append($0) }
    }

    func waitForForumsRequest() async {
        if startedForums > 0 { startedForums -= 1; return }
        await withCheckedContinuation { forumStartWaiters.append($0) }
    }

    func succeedNextProfile(_ profile: AuthenticatedProfileSummary) {
        profileResults.removeFirst().resume(returning: profile)
    }

    func succeedNextForums(_ page: FollowedForumsPage) {
        forumResults.removeFirst().resume(returning: page)
    }

    private func notifyProfileStart() {
        if profileStartWaiters.isEmpty { return }
        profileStartWaiters.removeFirst().resume()
    }

    private func notifyForumStart() {
        if forumStartWaiters.isEmpty { return }
        forumStartWaiters.removeFirst().resume()
    }
}

private struct FakeAuthenticatedService: AuthenticatedTiebaServing {
    let profile: AuthenticatedProfileSummary
    let pages: [Int: Result<FollowedForumsPage, Error>]
    let profileError: Error?
    init(profile: AuthenticatedProfileSummary, pages: [Int: Result<FollowedForumsPage, Error>] = [:], profileError: Error? = nil) { self.profile = profile; self.pages = pages; self.profileError = profileError }
    func fetchCurrentProfile() async throws -> AuthenticatedProfileSummary { if let profileError { throw profileError }; return profile }
    func fetchFollowedForums(page: Int, pageSize: Int) async throws -> FollowedForumsPage { try pages[page]?.get() ?? .init(page: page, forums: [], hasMore: false) }
}

private struct FavoriteMutationService: AuthenticatedTiebaServing {
    let initial: AuthenticatedFavoriteThread?
    let removeError: Error?

    init(initial: AuthenticatedFavoriteThread? = nil, removeError: Error? = nil) {
        self.initial = initial
        self.removeError = removeError
    }

    func fetchCurrentProfile() async throws -> AuthenticatedProfileSummary {
        .init(userID: "42", displayName: "测试用户", portraitURL: nil, forumCount: nil, followCount: nil, fanCount: nil)
    }

    func fetchFollowedForums(page: Int, pageSize: Int) async throws -> FollowedForumsPage {
        .init(page: page, forums: [], hasMore: false)
    }

    func fetchFavoriteThreads(offset: Int, pageSize: Int) async throws -> AuthenticatedFavoriteThreadsPage {
        .init(offset: offset, threads: initial.map { [$0] } ?? [], hasMore: false)
    }

    func addFavorite(threadID: Int64, postID: Int64) async throws {}

    func removeFavorite(threadID: Int64, forumID: Int64?) async throws {
        if let removeError { throw removeError }
    }
}

private enum AuthenticatedFixtureError: Error { case offline }

private func makeAuthenticatedMessage(id: String, content: String) -> AuthenticatedMessage {
    .init(
        id: id,
        senderName: "测试用户",
        senderAvatarURL: nil,
        content: content,
        quotedContent: nil,
        forumID: 1,
        forumName: "测试吧",
        threadID: 123,
        postID: 456,
        threadTitle: "测试主题",
        createdAt: .now,
        isComment: false
    )
}

@MainActor
private final class MessageFixtureService: AuthenticatedTiebaServing {
    struct Request: Equatable, Sendable {
        let kind: AuthenticatedMessageKind
        let page: Int
    }

    let pages: [AuthenticatedMessageKind: [Int: AuthenticatedMessagesPage]]
    private(set) var requests: [Request] = []

    init(pages: [AuthenticatedMessageKind: [Int: AuthenticatedMessagesPage]]) {
        self.pages = pages
    }

    func fetchCurrentProfile() async throws -> AuthenticatedProfileSummary {
        throw AuthenticatedTiebaClientError.invalidResponse
    }

    func fetchFollowedForums(page: Int, pageSize: Int) async throws -> FollowedForumsPage {
        throw AuthenticatedTiebaClientError.invalidResponse
    }

    func fetchMessages(kind: AuthenticatedMessageKind, page: Int, pageSize: Int) async throws -> AuthenticatedMessagesPage {
        requests.append(.init(kind: kind, page: page))
        return pages[kind]?[page] ?? .init(page: page, messages: [], hasMore: false)
    }
}

private func formFields(from request: URLRequest) throws -> [String: String] {
    let body = try #require(request.httpBody.flatMap { String(data: $0, encoding: .utf8) })
    return Dictionary(uniqueKeysWithValues: body.split(separator: "&").compactMap { item in
        let pieces = item.split(separator: "=", maxSplits: 1).map(String.init)
        guard pieces.count == 2,
              let key = pieces[0].removingPercentEncoding,
              let value = pieces[1].removingPercentEncoding else { return nil }
        return (key, value)
    })
}
