import SwiftUI
import FocusCore

// FOCUS Mac 1.0.9 — model actions ported from Windows 1.8.2 (전체 초기화) and 1.9.0 (글꼴).
@MainActor
extension AppModel {
    // MARK: 글꼴

    /// Reads Preferences.FontChoice into FocusFont and the view key.
    func applyFontChoice() {
        let id = FocusFont.choice(prefs.fontChoice).id
        FocusFont.current = id
        if fontKey != id { fontKey = id }
    }

    /// Settings → 글꼴. Saves, then rebuilds the windows in the new font.
    func setFont(_ id: String) -> String? {
        let old = prefs.fontChoice
        prefs.fontChoice = id == "round" ? "" : id
        if let error = savePrefsQuietly() {
            prefs.fontChoice = old
            return error
        }
        applyFontChoice()
        return nil
    }

    // MARK: 전체 초기화 (Windows MainWindow.ResetAllData)

    /// Why a full reset can't run now, or nil.
    var fullResetBlocker: String? {
        if focus != nil { return "집중 세션을 먼저 종료해 주세요." }
        if !store.prefsLoaded { return "설정 파일이 손상돼 저장이 막혀 있어요. 먼저 백업 · 복원에서 복구해 주세요." }
        return nil
    }

    /// Wipes every task, record and setting after a full backup (Store.resetAll), back to a fresh install:
    /// light theme, no unavailable time, no goals, no night records, start quest shown again.
    func resetEverything() -> String {
        if let blocker = fullResetBlocker { return blocker }
        if let error = store.resetAll() {
            return error.hasPrefix("초기화 실패") ? error : "안전 백업에 실패해서 지우지 않았어요.\n" + error
        }
        reload()
        theme = "light"
        try? FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try? theme.write(to: store.themeFile, atomically: true, encoding: .utf8)
        applyFontChoice()
        page = .today
        showOnboarding = false
        notify("전체 초기화 완료. 처음 설치한 상태예요.")
        return "전체 초기화 완료. 처음 설치한 상태예요. 다음에 관리 창을 열면 시작 퀘스트가 다시 떠요.\n되돌리려면 설정 → 자동 백업 · 복원에서 초기화 직전 백업을 고르세요."
    }
}
