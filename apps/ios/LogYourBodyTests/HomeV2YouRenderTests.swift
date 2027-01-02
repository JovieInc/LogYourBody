//
// HomeV2YouRenderTests.swift
// LogYourBodyTests
//
import SwiftUI
import XCTest
@testable import LogYourBody

/// Renders the You page and its rows at normal and largest accessibility text
/// on the 393 x 852 page from the drawings, with made-up data. Images are
/// attached for review; there is no pixel-golden dependency.
@MainActor
final class HomeV2YouRenderTests: XCTestCase {
    private let size = CGSize(width: 393, height: 852)
    private let outcomeDay = Date(timeIntervalSince1970: 1_803_772_800)

    func testThePageRendersAtNormalAndLargestText() throws {
        for textSize in [DynamicTypeSize.large, .accessibility5] {
            let image = try renderInWindow(NavigationStack { HomeV2YouView() }, textSize: textSize)
            XCTAssertEqual(image.size.width, size.width, accuracy: 1)
            XCTAssertEqual(image.size.height, size.height, accuracy: 1)
            attach(image, "home-v2-you-page-\(textSize)")
            XCTAssertGreaterThan(try lightPixelCount(image), 200, "\(textSize): the page drew no text")
        }
    }

    func testEverySectionRendersAtNormalAndLargestText() throws {
        for textSize in [DynamicTypeSize.large, .accessibility5] {
            let image = try render(AnyView(SectionsHarness(outcomeDay: outcomeDay)), textSize: textSize)
            XCTAssertGreaterThan(image.size.height, HomeV2YouLayout.rowHeight * 18, "\(textSize)")
            attach(image, "home-v2-you-sections-\(textSize)")
        }
    }

    func testRowsAreFortyEightHighAtNormalText() {
        let row = HomeV2YouRowContent(title: "Birthday") { HomeV2YouValue(text: "May 4, 1994", isStrong: true) }
        let height = fit(AnyView(row), width: size.width, textSize: .large).height
        XCTAssertEqual(height, HomeV2YouLayout.rowHeight, accuracy: 1)
    }

    /// At the largest size the value moves under its title: the row holds both
    /// heights, so the value is never drawn over the title.
    func testAValueMovesUnderItsTitleAtLargestText() {
        let cases: [(String, String)] = [
            ("Birthday", "September 30, 1994"),
            ("Plan", "Renews Dec 23, 2027"),
            ("Other connections", "1")
        ]
        let inner = size.width - HomeV2Tokens.Space.inset * 2
        for (title, value) in cases {
            let row = fit(AnyView(HomeV2YouRowContent(title: title, showsChevron: true) { HomeV2YouValue(text: value) }),
                          width: size.width, textSize: .accessibility5)
            let titleSize = fit(AnyView(titleText(title)), width: inner, textSize: .accessibility5)
            let valueSize = fit(AnyView(HomeV2YouValue(text: value)), width: inner, textSize: .accessibility5)
            let oneLine = fit(AnyView(HStack { titleText(title); HomeV2YouValue(text: value) }.fixedSize()),
                              width: 2_000, textSize: .accessibility5)
            if oneLine.width > inner {
                XCTAssertGreaterThanOrEqual(row.height + 1, titleSize.height + valueSize.height, "\(title) stacks")
            }
            XCTAssertLessThanOrEqual(row.width, size.width + 0.5, title)
        }
    }

    /// At normal text the note fits inside the 48 point row; at the largest
    /// size the row grows by the note's line. Either way it never covers the title.
    func testTheNoteUnderARowAddsALineInsteadOfCoveringIt() {
        for textSize: DynamicTypeSize in [.large, .accessibility5] {
            let plain = fit(AnyView(HomeV2YouRowContent(title: "Daily weigh-in") { HomeV2YouValue(text: "7:00 AM") }),
                            width: size.width, textSize: textSize)
            let noted = fit(AnyView(HomeV2YouRowContent(title: "Daily weigh-in", note: .couldNotSave) {
                HomeV2YouValue(text: "7:00 AM")
            }), width: size.width, textSize: textSize)
            let title = fit(AnyView(titleText("Daily weigh-in")), width: size.width, textSize: textSize)
            let note = fit(AnyView(HomeV2YouNoteLine(note: .couldNotSave)), width: size.width, textSize: textSize)
            XCTAssertGreaterThanOrEqual(noted.height + 0.5, title.height + note.height + 2, "\(textSize): no overlap")
            XCTAssertGreaterThanOrEqual(noted.height, HomeV2YouLayout.rowHeight)
            if textSize.isAccessibilitySize {
                XCTAssertGreaterThan(noted.height, plain.height, "The largest text adds a line for the note")
            }
        }
    }

    private func titleText(_ title: String) -> some View {
        Text(title).scaledSystemFont(size: HomeV2Tokens.TypeSize.title, relativeTo: .body)
    }

    private func fit(_ view: AnyView, width: CGFloat, textSize: DynamicTypeSize) -> CGSize {
        let host = UIHostingController(rootView: AnyView(view.environment(\.dynamicTypeSize, textSize)))
        return host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
    }

    private func attach(_ image: UIImage, _ name: String) {
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// ImageRenderer cannot draw a NavigationStack, and on iOS 27 trying to stops the test process.
    /// A window draws the page itself.
    private func renderInWindow(_ view: some View, textSize: DynamicTypeSize) throws -> UIImage {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: view
            .environment(\.dynamicTypeSize, textSize)
            .environment(\.colorScheme, .dark)
            .transaction { $0.disablesAnimations = true })
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { context in
            if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) {
                window.layer.render(in: context.cgContext)
            }
        }
    }

    private func lightPixelCount(_ image: UIImage) throws -> Int {
        let source = try XCTUnwrap(image.cgImage)
        var gray = [UInt8](repeating: 0, count: source.width * source.height)
        try gray.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: source.width, height: source.height, bitsPerComponent: 8,
                bytesPerRow: source.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        }
        return gray.filter { $0 > 128 }.count
    }

    private func render(_ view: AnyView, textSize: DynamicTypeSize) throws -> UIImage {
        let content = view
            .frame(width: size.width)
            .fixedSize(horizontal: false, vertical: true)
            .background(HomeV2Tokens.Colors.canvas)
            .environment(\.dynamicTypeSize, textSize)
            .environment(\.colorScheme, .dark)
            .transaction { $0.disablesAnimations = true }
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        return try XCTUnwrap(renderer.uiImage)
    }
}

/// Every row of nm-you and nm-you2 with made-up values.
private struct SectionsHarness: View {
    let outcomeDay: Date
    @State private var system = MeasurementSystem.imperial
    @State private var reminder = true
    @State private var time = Date(timeIntervalSince1970: 25_200)
    @State private var faceID = true
    @State private var removeFromPhotos = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: HomeV2Tokens.Space.compact) {
                HomeV2YouAvatar(url: nil, initials: "AM")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Alex Moreno")
                        .font(HomeV2Tokens.Editor.display(size: HomeV2YouLayout.nameSize, weight: .medium, relativeTo: .title))
                    Text("alex@example.com")
                        .scaledSystemFont(size: HomeV2Tokens.TypeSize.secondary, relativeTo: .subheadline)
                        .foregroundStyle(HomeV2Tokens.Colors.secondary)
                }
            }
            .padding(.horizontal, HomeV2Tokens.Space.inset)
            HomeV2YouSectionHeader(title: "You")
            row("Birthday", "May 4, 1994", strong: true)
            row("Height", "5' 10\"", strong: true)
            HomeV2YouRowContent(title: "Goals") {
                HStack(spacing: HomeV2Tokens.Space.row) {
                    HomeV2RowValue(value: "175", unit: "lb")
                    HomeV2DateTile(date: outcomeDay, calendar: HomeV2YouPolicy.outcomeDateCalendar)
                }
            }
            HomeV2YouSectionHeader(title: "App")
            HomeV2YouUnitsRow(system: $system)
            HomeV2YouReminderRow(isOn: $reminder, time: $time, note: .couldNotSave, onTimeChange: { _, _ in })
            HomeV2YouToggleRow(row: .faceID, isOn: $faceID)
            row("Apple Health", "On", chevron: true)
            row("Other connections", "1", chevron: true)
            HomeV2YouSectionHeader(title: "Plan")
            row("Pro", "Renews Dec 23, 2027", chevron: true)
            row("Restore purchases", nil, chevron: true)
            HomeV2YouSectionHeader(title: "Data")
            row("Bring in old photos", nil, chevron: true)
            row("Scan history", "2", chevron: true)
            row("Export everything", nil, chevron: true)
            HomeV2YouToggleRow(row: .removeFromPhotos, isOn: $removeFromPhotos)
            HomeV2YouSectionHeader(title: "Account")
            row("Active sessions", nil, chevron: true)
            row("Help and feedback", nil, chevron: true)
            row("Terms and privacy", nil, chevron: true)
            row("Delete account", nil, chevron: true)
            HomeV2SmallButton(title: "Log out", style: .quiet, identifier: "logout") {}
                .padding(.horizontal, HomeV2Tokens.Space.inset)
        }
    }

    private func row(_ title: String, _ value: String?, strong: Bool = false, chevron: Bool = false) -> some View {
        HomeV2YouRowContent(title: title, showsChevron: chevron) {
            if let value {
                HomeV2YouValue(text: value, isStrong: strong)
            }
        }
    }
}
