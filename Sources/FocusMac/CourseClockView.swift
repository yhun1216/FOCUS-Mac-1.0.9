import SwiftUI
import Foundation
import FocusCore

private final class ClockNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum CourseClockProbe {
    static func measure(_ text: String) async -> Int? {
        guard let url = URL(string: text), ["https", "http"].contains(url.scheme ?? ""), url.host != nil else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        config.urlCache = nil
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config, delegate: ClockNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
        var samples: [CourseClock.Sample] = []
        let stop = Date().addingTimeInterval(5)
        for _ in 0..<40 {
            if Task.isCancelled || Date() >= stop { break }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
            request.httpMethod = "HEAD"
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            let start = Date()
            guard let (_, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse,
                  let header = http.value(forHTTPHeaderField: "Date"), let server = formatter.date(from: header) else { return nil }
            if http.statusCode >= 400 { return nil }
            let end = Date()
            samples.append(.init(sent: start, received: end, server: server))
            try? await Task.sleep(nanoseconds: 110_000_000)
        }
        return CourseClock.offset(Array(samples.dropFirst()))
    }
}

struct CourseClockLabel: View {
    let offset: Int
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 0.01)) { ctx in
            let date = ctx.date.addingTimeInterval(Double(offset) / 1000)
            Text(Fmt.time.string(from: date) + String(format: ":%02d", Calendar.current.component(.second, from: date)) +
                 String(format: ".%02d", Calendar.current.component(.nanosecond, from: date) / 10_000_000))
                .monospacedDigit()
        }
    }
}

struct CourseClockCard: View {
    @EnvironmentObject var model: AppModel
    @State private var url = ""
    @State private var working = false
    @State private var message = ""
    var body: some View {
        FocusCard("수강신청 도우미") {
            HStack {
                CourseClockLabel(offset: model.prefs.courseClockOffsetMs).ff(25, bold: true)
                Spacer()
                Button(model.prefs.courseClockEnabled ? "메뉴 막대 시계 끄기" : "메뉴 막대에 시계 표시") {
                    change { $0.courseClockEnabled.toggle() }
                }.focusButton()
            }
            HStack {
                ForEach([-100, -10, 0, 10, 100], id: \.self) { ms in
                    Button(ms == 0 ? "0으로" : String(format: "%+.2f초", Double(ms)/1000)) {
                        change { $0.courseClockOffsetMs = ms == 0 ? 0 : $0.courseClockOffsetMs + ms }
                    }.focusButton()
                }
            }
            TextField("학교 수강신청 사이트 주소", text: $url).textFieldStyle(.roundedBorder)
            Button(working ? "서버 시각 확인 중…" : "서버 시간에 자동 맞추기") {
                working = true
                let address = url
                Task {
                    let correction = await CourseClockProbe.measure(address)
                    working = false
                    if let correction {
                        change { $0.courseClockUrl = address; $0.courseClockOffsetMs = correction }
                        if message.isEmpty { message = "보정값 \(correction)ms 적용" }
                    } else { message = "서버 시각을 확인하지 못했어요. 직접 보정해 주세요." }
                }
            }.focusButton(.primary).disabled(working)
            Text("0.01초까지 표시하지만 서버 시각과의 실제 오차는 네트워크에 따라 달라져요.").ff(11).foregroundStyle(Theme.muted)
            if !message.isEmpty { Text(message).ff(12).foregroundStyle(Theme.muted) }
        }.onAppear { url = model.prefs.courseClockUrl }
    }
    private func change(_ edit: (inout Preferences) -> Void) {
        let old = model.prefs
        edit(&model.prefs)
        if let error = model.savePrefsQuietly() { model.prefs = old; message = error }
        else { message = "" }
    }
}
