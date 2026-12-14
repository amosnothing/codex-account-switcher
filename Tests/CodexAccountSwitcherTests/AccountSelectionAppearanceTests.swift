import AppKit
import SwiftUI
import SwitcherCore
import Testing

@testable import CodexAccountSwitcher

@MainActor
struct AccountSelectionAppearanceTests {
    @Test(arguments: [ColorScheme.light, .dark], [AppLanguage.english, .simplifiedChinese, .italian])
    func selectedRowsHaveAnUnambiguousBorderAndFitTheMenu(scheme: ColorScheme, language: AppLanguage) throws {
        let active = try render(row(active: true, language: language), scheme: scheme)
        let inactive = try render(row(active: false, language: language), scheme: scheme)
        #expect(active.width == 376 && inactive.width == 376)
        #expect(active.height == inactive.height)
        let activeBitmap = NSBitmapImageRep(cgImage: active)
        let inactiveBitmap = NSBitmapImageRep(cgImage: inactive)
        let selectedBorder = try #require(activeBitmap.colorAt(x: 1, y: active.height / 2)?.usingColorSpace(.deviceRGB))
        let normalBorder = try #require(inactiveBitmap.colorAt(x: 1, y: inactive.height / 2)?.usingColorSpace(.deviceRGB))
        let difference = abs(selectedBorder.redComponent - normalBorder.redComponent)
            + abs(selectedBorder.greenComponent - normalBorder.greenComponent)
            + abs(selectedBorder.blueComponent - normalBorder.blueComponent)
        #expect(difference > 0.3)

        if let directory = ProcessInfo.processInfo.environment["SWITCHER_POPOVER_CAPTURE_DIR"] {
            let preview = try render(
                VStack(spacing: 8) {
                    row(active: true, language: language)
                    row(active: false, language: language)
                }.padding(12).background(SwitcherDesign.canvas), scheme: scheme, width: 400)
            let url = URL(fileURLWithPath: directory)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try #require(NSBitmapImageRep(cgImage: preview).representation(using: .png, properties: [:]))
                .write(to: url.appending(path: "account-selection-\(language.rawValue)-\(scheme == .dark ? "dark" : "light").png"))
        }
    }

    @Test(arguments: [AppLanguage.english, .simplifiedChinese, .italian])
    func equalQuotaPercentagesHaveAlignedBars(language: AppLanguage) throws {
        let image = try render(row(active: false, language: language, weeklyRemaining: 61), scheme: .light)
        let bitmap = NSBitmapImageRep(cgImage: image)
        var bars: [ClosedRange<Int>] = []
        var currentBar: ClosedRange<Int>?
        for y in 0..<image.height {
            let accentPixels = (68..<(image.width - 12)).filter { x in
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
                return color.greenComponent - color.redComponent > 0.13
                    && color.blueComponent - color.redComponent > 0.13
            }
            if let first = accentPixels.first, let last = accentPixels.last, last - first > 15 {
                if currentBar.map({ last - first > $0.upperBound - $0.lowerBound }) ?? true {
                    currentBar = first...last
                }
            } else if let bar = currentBar {
                bars.append(bar)
                currentBar = nil
            }
        }
        #expect(bars.count == 2)
        #expect(bars.first == bars.last)
    }

    @Test
    func rowsStayCompactEnoughToShowFiveWithoutScrolling() throws {
        let expandedHeight = try render(row(active: false, language: .simplifiedChinese), scheme: .light).height
        let manual = AccountRow(
            account: AccountProfile(
                id: UUID(), displayName: "openrouter", email: nil,
                accountID: nil, createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                apiBaseURL: "https://openrouter.ai/api/v1"),
            usageState: .idle, subscription: nil, subscriptionState: .idle,
            isActive: true, language: .simplifiedChinese, showsFiveHourUsage: true,
            now: Date(timeIntervalSince1970: 1_799_800_000))
        let manualHeight = try render(manual, scheme: .light).height
        // 5 expanded rows at this height plus header/footer fit a typical popover
        // without the account list scrolling.
        #expect(expandedHeight <= 88)
        #expect(manualHeight <= 72)
        #expect(manualHeight < expandedHeight)
    }

    private func row(active: Bool, language: AppLanguage, weeklyRemaining: Int = 94) -> some View {
        AccountRow(
            account: AccountProfile(id: UUID(), displayName: "Workspace", email: "workspace@example.test",
                accountID: "fixture", createdAt: Date(timeIntervalSince1970: 1_800_000_000)),
            usageState: .loaded(WeeklyUsage(remainingPercent: weeklyRemaining,
                resetsAt: Date(timeIntervalSince1970: 1_800_000_000), fiveHourRemainingPercent: 61,
                fiveHourResetsAt: Date(timeIntervalSince1970: 1_799_900_000))),
            subscription: nil, subscriptionState: .idle, isActive: active,
            language: language, showsFiveHourUsage: true, now: Date(timeIntervalSince1970: 1_799_800_000))
    }

    private func render<Content: View>(_ content: Content, scheme: ColorScheme, width: CGFloat = 376) throws -> CGImage {
        let renderer = ImageRenderer(content: content.frame(width: width)
            .background(SwitcherDesign.canvas).environment(\.colorScheme, scheme))
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        var image: CGImage?
        NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            image = renderer.cgImage
        }
        return try #require(image)
    }
}
