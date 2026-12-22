import SwiftUI
import AppKit

// macOS-only presentation tokens. Shared card and control sizes do not affect
// the scheduling engine or the user's persisted data.
enum MacAppearance {
    static let panelRadius: CGFloat = 12
    static let rowRadius: CGFloat = 8
    static let controlRadius: CGFloat = 8
    static let tabRadius: CGFloat = 8
    static let quietBorder = Theme.line.opacity(0.62)

    static func controlFont(_ size: CGFloat, strong: Bool = false) -> Font {
        .system(size: size, weight: strong ? .semibold : .regular)
    }

    static func motion(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.16)
    }
}

// A single visual-effect view for the manager's sidebar, not one per card.
// Use a solid fill when Reduce Transparency is enabled.
struct MacSidebarBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            Theme.rail
        } else {
            SidebarVisualEffect()
                .overlay(Theme.rail.opacity(0.72))
        }
    }
}

private struct SidebarVisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Shared, quiet background/border for entry fields; stronger stroke on focus.
struct MacFieldSurface: ViewModifier {
    var focused = false
    var invalid = false

    func body(content: Content) -> some View {
        content
            .background(Theme.field, in: RoundedRectangle(cornerRadius: MacAppearance.controlRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: MacAppearance.controlRadius, style: .continuous)
                    .strokeBorder(invalid ? Theme.errorInk : focused ? Theme.accent : MacAppearance.quietBorder,
                                  lineWidth: invalid || focused ? 1.5 : 0.75)
                    .allowsHitTesting(false)
            }
    }
}

/// Lightweight native-style hover/press feedback, scoped to this control.
/// No cursor stack mutations or animations attached to model timer ticks.
struct MacControlFeedback: ViewModifier {
    var pressed: Bool
    var selected = false
    var radius: CGFloat = MacAppearance.controlRadius
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.primary.opacity(enabled && hovering && !selected ? 0.045 : 0))
                    .allowsHitTesting(false)
            }
            .opacity(!enabled ? 0.46 : pressed ? 0.76 : 1)
            .animation(MacAppearance.motion(reduceMotion), value: hovering)
            .animation(MacAppearance.motion(reduceMotion), value: pressed)
            .onHover { hovering = $0 }
    }
}

extension View {
    func macField(focused: Bool = false, invalid: Bool = false) -> some View {
        modifier(MacFieldSurface(focused: focused, invalid: invalid))
    }
}

/// Fade only the incoming page. Unlike an animated container transition,
/// this never keeps two expensive dashboards alive at the same time.
struct MacPageEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion || visible ? 1 : 0.88)
            .onAppear {
                withAnimation(MacAppearance.motion(reduceMotion)) { visible = true }
            }
    }
}

/// Menu-bar popover commands are rows, not a stack of oversized buttons.
struct MacMenuRowStyle: ButtonStyle {
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(MacAppearance.controlFont(13))
            .foregroundStyle(destructive ? Theme.errorInk : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 29, alignment: .leading)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
            .modifier(MacControlFeedback(pressed: configuration.isPressed))
    }
}

/// Diagonal hatch used for unavailable time (Windows 1.6.3) and past time in the seat planner.
/// One Canvas per tile; nothing animates.
struct MacHatch: View {
    var color: Color
    var spacing: CGFloat = 7
    var lineWidth: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += spacing
            }
            context.stroke(path, with: .color(color), lineWidth: lineWidth)
        }
        .allowsHitTesting(false)
    }
}
