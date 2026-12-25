import Foundation
import Testing
@testable import Tieba

@Suite
struct TiebaAppVersionTests {
    @Test func versionAndBuildComeFromMetadata() {
        #expect(TiebaAppVersion(version: "0.1.0", build: "2").display == "0.1.0 (2)")
        #expect(TiebaAppVersion(version: "1.2.3", build: "123").display == "1.2.3 (123)")
        #expect(TiebaAppVersion().display == TiebaAppVersion(
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString"),
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion")
        ).display)
    }

    @Test func malformedOrMissingValuesDoNotInventVersions() {
        #expect(TiebaAppVersion(version: nil, build: nil).display == "未知 (未知)")
        #expect(TiebaAppVersion(version: "0..1", build: "2.3").display == "未知 (未知)")
        #expect(TiebaAppVersion(version: "测试 1.0", build: 2).display == "未知 (未知)")
        #expect(TiebaAppVersion(version: "0.1.0", build: "").display == "0.1.0 (未知)")
        #expect(TiebaAppVersion(version: "0.1.0", build: "0").display == "0.1.0 (未知)")
    }
}
