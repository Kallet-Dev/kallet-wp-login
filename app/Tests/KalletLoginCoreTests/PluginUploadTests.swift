import XCTest
@testable import KalletLoginCore

final class PluginUploadTests: XCTestCase {
    func testSFTPAbsoluteAndRelative() {
        var c = UploadConfig(proto: "sftp", host: "sftp.example.com", port: "2222", user: "u", dir: "/app_1/wp-content/mu-plugins")
        XCTAssertEqual(PluginUpload.remoteURL(c), "sftp://sftp.example.com:2222/app_1/wp-content/mu-plugins/kallet-wp-login.php")
        c.dir = "wp-content/mu-plugins/"
        c.port = ""
        XCTAssertEqual(PluginUpload.remoteURL(c), "sftp://sftp.example.com/~/wp-content/mu-plugins/kallet-wp-login.php")
    }

    func testFTPUsesLoginDirAndStripsSchemeFromHost() {
        let c = UploadConfig(proto: "ftps", host: "ftp://ftp.example.com/", user: "u", dir: "/wp-content/mu-plugins")
        XCTAssertEqual(PluginUpload.remoteURL(c), "ftp://ftp.example.com/wp-content/mu-plugins/kallet-wp-login.php")
    }

    func testRejectsBadInput() {
        XCTAssertNil(PluginUpload.remoteURL(UploadConfig(host: "")))
        XCTAssertNil(PluginUpload.remoteURL(UploadConfig(host: "a b.se")))
        XCTAssertNil(PluginUpload.remoteURL(UploadConfig(host: "a.se", port: "99999")))
        XCTAssertNil(PluginUpload.remoteURL(UploadConfig(proto: "http", host: "a.se")))
    }

    func testPathTraversalSegmentsAreDropped() {
        let c = UploadConfig(proto: "ftp", host: "a.se", user: "u", dir: "../../etc/./x")
        XCTAssertEqual(PluginUpload.remoteURL(c), "ftp://a.se/etc/x/kallet-wp-login.php")
    }

    func testCurlConfigQuotesPasswordAndHidesItFromArguments() throws {
        let c = UploadConfig(proto: "ftps", host: "a.se", user: "me", dir: "mu")
        let text = try XCTUnwrap(PluginUpload.curlConfig(c, password: "p\"a\\ss\nx", localFile: "/tmp/k.php"))
        XCTAssertTrue(text.contains("user = \"me:p\\\"a\\\\ss\\nx\""))
        XCTAssertTrue(text.contains("ssl-reqd"))
        XCTAssertTrue(text.contains("ftp-create-dirs"))
        XCTAssertTrue(text.contains("upload-file = \"/tmp/k.php\""))
    }

    func testSiteWithoutUploadStillDecodesFromOldJSON() throws {
        let old = #"[{"id":"\#(UUID().uuidString)","name":"A","url":"https://a.se","user":"x"}]"#
        let sites = try JSONDecoder().decode([Site].self, from: Data(old.utf8))
        XCTAssertNil(sites[0].upload)
    }
}

final class SSHTargetTests: XCTestCase {
    func testRelativeAndAbsolute() {
        let a = PluginUpload.sshTarget(UploadConfig(proto: "sftp", host: "h.example", port: "22017", user: "u", dir: "wp-content/mu-plugins"))
        XCTAssertEqual(a?.dir, "wp-content/mu-plugins")
        XCTAssertEqual(a?.port, "22017")
        let b = PluginUpload.sshTarget(UploadConfig(proto: "sftp", host: "h.example", port: "", user: "u", dir: "/app_1/../wp-content/mu-plugins"))
        XCTAssertEqual(b?.dir, "/app_1/wp-content/mu-plugins")
    }
    func testRejectsUnsafe() {
        XCTAssertNil(PluginUpload.sshTarget(UploadConfig(proto: "sftp", host: "-oProxy", port: "", user: "u", dir: "a")))
        XCTAssertNil(PluginUpload.sshTarget(UploadConfig(proto: "sftp", host: "h", port: "", user: "u", dir: "a'b")))
    }
}

final class KeyFileTests: XCTestCase {
    func testGeneratedSecretIsAcceptedAndUnique() throws {
        let a = PluginUpload.generateSecret(), b = PluginUpload.generateSecret()
        XCTAssertEqual(a.count, 64)
        XCTAssertNotEqual(a, b)
        let php = try XCTUnwrap(PluginUpload.keyFileContents(secret: a))
        XCTAssertTrue(php.contains("define( 'KALLET_LOGIN_SECRET', '\(a)' )"))
    }
    func testRejectsBadSecret() {
        XCTAssertNil(PluginUpload.keyFileContents(secret: "short"))
        XCTAssertNil(PluginUpload.keyFileContents(secret: String(repeating: "x'", count: 20)))
    }
    func testFolderSuggestions() {
        let out = "./app_5277/wp-content\n./wp-content\n./app_5277/wp-content/themes\n/etc/wp-content\n./a b/wp-content\n"
        XCTAssertEqual(PluginUpload.muPluginDirs(fromFind: out), ["wp-content/mu-plugins", "app_5277/wp-content/mu-plugins"])
    }
}
