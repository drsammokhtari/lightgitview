import SwiftUI

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
extension Color {
    /// #0F766E on light, #5EEAD4 on dark (readable text). The icon uses the same teal.
    static let brand = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: 0x5EEAD4) : NSColor(hex: 0x0F766E)
    })
}

@main
struct LightGitViewApp: App {
    @StateObject private var store = Store()
    init() {
        // Headless check used by scripts/selftest.sh: prints what the app would show, then exits.
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--selftest"), i + 1 < a.count {
            let ws = URL(fileURLWithPath: a[i + 1])
            Task { @MainActor in
                Store.captureRoot = ws.path   // keeps the check from writing the saved settings
                let s = Store(); s.roots = [ws.path]; s.extraRepos = []
                await s.scan()
                for r in s.repos {
                    let t = s.statuses[r.id] ?? RepoStatus()
                    print("\(r.name) branch=\(t.branch) upstream=\(t.upstream ?? "-") ahead=\(t.ahead) behind=\(t.behind) changed=\(t.tracked) untracked=\(t.untracked) added=\(t.added) deleted=\(t.deleted)")
                }
                // New features, checked on the sample repos.
                if let alpha = s.allRepos.first(where: { $0.name == "alpha-api" }) {
                    await s.ignore(alpha, patterns: [IgnoreScope.ext.pattern(for: "notes.txt")!])
                    print("ignore-ext notes-listed=\(s.statuses[alpha.id]?.changes.contains { $0.path == "notes.txt" } ?? true) gitignore-listed=\(s.statuses[alpha.id]?.changes.contains { $0.path == ".gitignore" } ?? false)")
                    await s.ignore(alpha, patterns: [IgnoreScope.file.pattern(for: "README.md")!], untrack: ["README.md"])
                    let rd = s.statuses[alpha.id]?.changes.first { $0.path == "README.md" }
                    print("ignore-tracked README code=\(rd?.code ?? "gone")")
                }
                print("scopes \(IgnoreScope.file.pattern(for: "src/a.py")!) \(IgnoreScope.folder.pattern(for: "src/a.py")!) \(IgnoreScope.ext.pattern(for: "src/a.py")!) \(IgnoreScope.file.pattern(for: "ref/x/")!)")
                print("remotes \(GitHubRemote.slug(from: "git@github.com:me/app.git") ?? "nil") \(GitHubRemote.slug(from: "https://github.com/me/app") ?? "nil") \(GitHubRemote.slug(from: "https://github.com/me/app.git/") ?? "nil") \(GitHubRemote.slug(from: "git@gitlab.com:me/app.git") ?? "nil") \(GitHubRemote.slug(from: "/tmp/x.git") ?? "nil")")
                let tmpParent = NSTemporaryDirectory() + "clone-parent-\(Int.random(in: 1000...9999))"
                try? FileManager.default.createDirectory(atPath: tmpParent, withIntermediateDirectories: true)
                let remote = ws.path + "/.remotes/alpha-api.git"
                let cerr = await s.cloneRepo(source: remote, parent: tmpParent, folder: "alpha-copy", workspaceIDs: [], newWorkspace: "Cloned")
                let inWs = s.workspaces.first { $0.name == "Cloned" }?.repos.contains(tmpParent + "/alpha-copy") ?? false
                let dup = await s.cloneRepo(source: remote, parent: tmpParent, folder: "alpha-copy", workspaceIDs: [])
                let bad = await s.cloneRepo(source: "/no/such/remote.git", parent: tmpParent, folder: "nope", workspaceIDs: [])
                print("clone err=\(cerr ?? "none") listed=\(s.allRepos.contains { $0.name == "alpha-copy" }) inWorkspace=\(inWs) duplicate=\(dup != nil) failedLeftover=\(FileManager.default.fileExists(atPath: tmpParent + "/nope")) folder=\(CloneSource.folderName(from: "git@github.com:me/app.git")) short=\(CloneSource.isShorthand("me/app")) url=\(CloneSource.isShorthand("https://github.com/me/app"))")
                var mk = NewRepo(); mk.name = "fresh-app"; mk.description = "A test"; mk.parent = tmpParent; mk.branch = "trunk"
                let mkErr = await s.makeLocalRepo(mk, gitignoreText: ".DS_Store\n", licenseText: NewRepo.fillLicense("Copyright (c) [year] [fullname]", year: 2026, holder: "Sam"))
                let mkDir = tmpParent + "/fresh-app"
                let mkBranch = await Git.run(["rev-parse", "--abbrev-ref", "HEAD"], in: URL(fileURLWithPath: mkDir)).out.trimmingCharacters(in: .whitespacesAndNewlines)
                let mkCount = await Git.run(["rev-list", "--count", "HEAD"], in: URL(fileURLWithPath: mkDir)).out.trimmingCharacters(in: .whitespacesAndNewlines)
                let mkFiles = await Git.run(["ls-files"], in: URL(fileURLWithPath: mkDir)).out.split(separator: "\n").joined(separator: ",")
                let mkDup = await s.makeLocalRepo(mk, gitignoreText: "", licenseText: "")
                var empty = mk; empty.name = "bare-app"; empty.readme = false
                let emptyErr = await s.makeLocalRepo(empty, gitignoreText: "", licenseText: "")
                let emptyCount = await Git.run(["rev-list", "--count", "HEAD"], in: URL(fileURLWithPath: tmpParent + "/bare-app")).out.trimmingCharacters(in: .whitespacesAndNewlines)
                print("create err=\(mkErr ?? "none") branch=\(mkBranch) commits=\(mkCount) files=\(mkFiles) duplicate=\(mkDup != nil) empty=\(emptyErr ?? "none")/\(emptyCount) names=\(NewRepo.problem(name: "ok-name_1.x") ?? "ok")|\(NewRepo.problem(name: "bad name") != nil)|\(NewRepo.problem(name: "..") != nil)|\(NewRepo.problem(name: "") != nil) license=\(NewRepo.fillLicense("[year] [fullname]", year: 2026, holder: "Sam"))")
                let cp = tmpParent + "/alpha-copy"
                let cr = Repo(url: URL(fileURLWithPath: cp))
                let id = ["-c", "user.name=T", "-c", "user.email=t@example.com"]
                _ = await Git.run(["branch", "feature-x"], in: cr.url); _ = await Git.run(["push", "-q", "origin", "feature-x"], in: cr.url)
                _ = await Git.run(["checkout", "-q", "-b", "wip"], in: cr.url)
                try? "x\n".write(toFile: cp + "/wip.txt", atomically: true, encoding: .utf8)
                _ = await Git.run(["add", "wip.txt"], in: cr.url); _ = await Git.run(id + ["commit", "-q", "-m", "wip"], in: cr.url)
                _ = await Git.run(["checkout", "-q", "main"], in: cr.url)
                let prot = await s.protectedNames(cr)
                let wipFacts = await s.branchFacts(cr, BranchInfo(name: "wip", isRemote: false, isCurrent: false, track: ""))
                let wipSafe = await s.deleteLocalBranch(cr, "wip", force: false)
                let wipForce = await s.deleteLocalBranch(cr, "wip", force: true)
                let fxLocal = await s.deleteLocalBranch(cr, "feature-x", force: false)
                let fxRemote = await s.deleteRemoteBranch(cr, "origin", "feature-x")
                let left = await Git.run(["branch", "-a"], in: cr.url).out
                print("branches protected=\(prot.contains("main")) unmerged=\(wipFacts.unmerged ?? -1) safeRefused=\((wipSafe ?? "").contains("not fully merged")) force=\(wipForce ?? "ok") local=\(fxLocal ?? "ok") remote=\(fxRemote ?? "ok") gone=\(!left.contains("feature-x") && !left.contains("wip"))")
                try? "fresh\n".write(toFile: cp + "/fresh.txt", atomically: true, encoding: .utf8)
                let rev0 = s.revision[cr.id] ?? 0
                await s.reload(cr)
                let treeHas = (s.trees[cr.id] ?? []).contains { $0.name == "fresh.txt" }
                let statusHas = s.statuses[cr.id]?.changes.contains { $0.path == "fresh.txt" } ?? false
                let slow = await Git.exec("/bin/sleep", ["5"], in: URL(fileURLWithPath: "/tmp"), timeout: 1)
                print("reload tree=\(treeHas) status=\(statusHas) revision=\((s.revision[cr.id] ?? 0) - rev0) timeout=\(slow.code)")
                let other = tmpParent + "/other"
                _ = await Git.run(["clone", "-q", remote, other], in: URL(fileURLWithPath: tmpParent))
                try? "p\n".write(toFile: other + "/p.txt", atomically: true, encoding: .utf8)
                _ = await Git.run(["add", "p.txt"], in: URL(fileURLWithPath: other)); _ = await Git.run(id + ["commit", "-q", "-m", "from other"], in: URL(fileURLWithPath: other))
                _ = await Git.run(["push", "-q", "origin", "main"], in: URL(fileURLWithPath: other))
                var pullErrors = 0
                for round in 0..<5 {
                    await withTaskGroup(of: Void.self) { g in
                        g.addTask { await s.refresh(cr, fetch: true) }
                        g.addTask { await s.refresh(cr, fetch: true) }
                        g.addTask { await s.pull(cr) }
                    }
                    if s.banner?.isError == true { pullErrors += 1 }
                    try? "r\(round)\n".write(toFile: other + "/p.txt", atomically: true, encoding: .utf8)
                    _ = await Git.run(id + ["commit", "-q", "-am", "round \(round)"], in: URL(fileURLWithPath: other))
                    _ = await Git.run(["push", "-q", "origin", "main"], in: URL(fileURLWithPath: other))
                }
                await s.pull(cr)
                print("pull errors=\(pullErrors) behind=\(s.statuses[cr.id]?.behind ?? -1) banner=\(s.banner?.isError == true ? "error" : "ok")")
                try? FileManager.default.removeItem(atPath: tmpParent)
                let tree = TreeBuilder.build(["src/b.py", "README.md", "src/a/x.txt", "docs/z.md", "src/a/y.txt"])
                let top = tree.map { $0.name + ($0.isDir ? "/" : "") }.joined(separator: ",")
                let srcKids = tree.first { $0.name == "src" }?.children?.map { $0.name + ($0.isDir ? "/" : "") }.joined(separator: ",") ?? "none"
                print("tree top=\(top) src=\(srcKids)")
                if let alpha = s.allRepos.first(where: { $0.name == "alpha-api" }) {
                    await s.loadTree(alpha)
                    print("repotree \((s.trees[alpha.id] ?? []).map { $0.name }.joined(separator: ","))")
                    // Files tree: add a folder to .gitignore.
                    try? FileManager.default.createDirectory(atPath: alpha.url.path + "/build", withIntermediateDirectories: true)
                    try? "x\n".write(toFile: alpha.url.path + "/build/out.bin", atomically: true, encoding: .utf8)
                    await s.loadTree(alpha)
                    let before = (s.trees[alpha.id] ?? []).contains { $0.name == "build" }
                    let buildTracked = await s.trackedCount(alpha, folder: "build")
                    let srcTracked = await s.trackedCount(alpha, folder: "src")
                    await s.ignore(alpha, patterns: ["/build/"])
                    await s.loadTree(alpha)
                    let after = (s.trees[alpha.id] ?? []).contains { $0.name == "build" }
                    let gi = (try? String(contentsOfFile: alpha.url.path + "/.gitignore", encoding: .utf8)) ?? ""
                    // Ignore a folder git tracks (stop tracking), then commit: the removal must be committed, not refused by git add.
                    let ip = NSTemporaryDirectory() + "ignore-commit-\(Int.random(in: 1000...9999))"
                    try? FileManager.default.createDirectory(atPath: ip + "/pkg/__pycache__", withIntermediateDirectories: true)
                    try? "a\n".write(toFile: ip + "/pkg/a.py", atomically: true, encoding: .utf8)
                    try? "b\n".write(toFile: ip + "/pkg/__pycache__/a.pyc", atomically: true, encoding: .utf8)
                    let ir = Repo(url: URL(fileURLWithPath: ip))
                    let iid = ["-c", "user.name=T", "-c", "user.email=t@example.com"]
                    _ = await Git.run(["init", "-q"], in: ir.url); _ = await Git.run(["add", "-A"], in: ir.url)
                    _ = await Git.run(iid + ["commit", "-q", "-m", "init"], in: ir.url)
                    _ = await Git.run(["config", "user.name", "T"], in: ir.url); _ = await Git.run(["config", "user.email", "t@example.com"], in: ir.url)
                    await s.ignore(ir, patterns: ["/pkg/__pycache__/"], untrack: ["pkg/__pycache__"])
                    s.ticked[ir.id] = Set((s.statuses[ir.id]?.changes ?? []).map(\.path)); s.messages[ir.id] = "ignore pycache"
                    await s.commit(ir)
                    let left = await Git.run(["ls-files"], in: ir.url).out.split(separator: "\n").joined(separator: ",")
                    print("ignorecommit banner=\(s.banner?.isError == true ? "error" : "ok") files=\(left) onDisk=\(FileManager.default.fileExists(atPath: ip + "/pkg/__pycache__/a.pyc")) clean=\(s.statuses[ir.id]?.changes.isEmpty ?? false)")
                    try? FileManager.default.removeItem(atPath: ip)
                    print("treeignore before=\(before) after=\(after) buildTracked=\(buildTracked) srcTracked>0=\(srcTracked > 0) listed=\(gi.contains("/build/"))")
                }
                if let alpha = s.allRepos.first(where: { $0.name == "alpha-api" }) {
                    let (t, why) = await s.fileForEditing(alpha, "src/api.py")
                    let (none, missing) = await s.fileForEditing(alpha, "no/such/file.txt")
                    let before = s.statuses[alpha.id]?.added ?? -1
                    let err = await s.saveFile(alpha, "src/api.py", (t ?? "") + "new line 13\n")
                    let after = s.statuses[alpha.id]?.added ?? -1
                    print("edit read=\(t != nil) why=\(why ?? "none") missing=\(none == nil && missing != nil) save=\(err ?? "ok") added=\(before)->\(after)")
                }
                let fixture = #"{"number":7,"title":"Add health check","body":"Adds /health","state":"OPEN","url":"https://example.com/pr/7","headRefName":"feat/health","baseRefName":"main","isDraft":false,"author":{"login":"jordan"},"additions":14,"deletions":3,"files":[{"path":"src/api.py","additions":12,"deletions":3},{"path":"README.md","additions":2,"deletions":0}],"comments":[{"author":{"login":"sam"},"body":"Looks good","createdAt":"2026-11-26T01:00:00Z"}],"reviews":[{"author":{"login":"sam"},"state":"APPROVED","body":"","submittedAt":"2026-11-26T02:00:00Z"}],"reviewDecision":"APPROVED"}"#
                let d = try? JSONDecoder().decode(PRDetail.self, from: Data(fixture.utf8))
                let parts = PRParser.splitDiff("diff --git a/src/api.py b/src/api.py\n+x\ndiff --git a/README.md b/README.md\n-y\n")
                print("pr files=\(d?.files.count ?? -1) comments=\(d?.comments.count ?? -1) reviews=\(d?.reviews.count ?? -1) open=\(d?.isOpen ?? false) diffs=\(parts.keys.sorted().joined(separator: ","))")
                if let j = a.firstIndex(of: "--sync-ws"), j + 1 < a.count {
                    let w2 = a[j + 1]
                    let s2 = Store(); s2.roots = [w2]; s2.extraRepos = []
                    await s2.scan()
                    func tip(_ n: String) async -> String { await Git.run(["rev-parse", "HEAD"], in: URL(fileURLWithPath: w2 + "/" + n)).out.trimmingCharacters(in: .whitespacesAndNewlines) }
                    func read(_ n: String, _ f: String) -> String { ((try? String(contentsOfFile: w2 + "/" + n + "/" + f, encoding: .utf8)) ?? "-").trimmingCharacters(in: .whitespacesAndNewlines) }
                    var before: [String: String] = [:]
                    for r in s2.repos { before[r.name] = await tip(r.name) }
                    let sum = await s2.syncRepos(s2.repos, scope: "Test")
                    let tags = s2.repos.compactMap { r in s2.syncTags[r.id].map { "\(r.name):\($0.label)" } }.sorted().joined(separator: ",")
                    var untouched = true
                    for n in ["s-overlap", "s-diverged", "s-conflict", "s-noup", "s-detached"] where await tip(n) != before[n] { untouched = false }
                    let remoteTip = await Git.run(["rev-parse", "main"], in: URL(fileURLWithPath: w2 + "/.remotes/s-ahead.git")).out.trimmingCharacters(in: .whitespacesAndNewlines)
                    let aheadPushed = remoteTip == (await tip("s-ahead"))
                    let merging = FileManager.default.fileExists(atPath: w2 + "/s-conflict/.git/MERGE_HEAD")
                    print("sync pulled=\(sum.pulled) pushed=\(sum.pushed) current=\(sum.current) skipped=\(sum.skipped) tags=\(tags)")
                    print("sync-safe untouched=\(untouched) overlapKept=\(read("s-overlap", "p.txt") == "local edit") dirtyKept=\(read("s-dirty-ok", "q.txt") == "local edit" && read("s-dirty-ok", "r2.txt") == "two") behindPulled=\(read("s-behind", "r1.txt") == "one") aheadPushed=\(aheadPushed) stillMerging=\(merging) busy=\(s2.syncing)")
                }
                exit(0)
            }
        }
    }
    var body: some Scene {
        WindowGroup("LightGitView") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 1380, minHeight: 600)
                .tint(.brand)
                .fontDesign(.monospaced)
                .task { await store.scan() }
        }
        .defaultSize(width: 1500, height: 820)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}
