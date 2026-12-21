import SwiftUI

// MARK: - Preset

/// A quick-pick value shown under the editor, so common values need no crown at all.
struct CrownValuePreset: Identifiable {
    let label: String
    let value: Double
    let spokenLabel: String

    var id: String { label }

    init(_ label: String, value: Double, spokenLabel: String? = nil) {
        self.label = label
        self.value = value
        self.spokenLabel = spokenLabel ?? label
    }
}

extension CrownValuePreset {
    /// Presets for "minutes before now" (custom activity time).
    static let minutesAgo: [CrownValuePreset] = [
        CrownValuePreset("Now", value: 0),
        CrownValuePreset("5m", value: 5, spokenLabel: "5 minutes ago"),
        CrownValuePreset("15m", value: 15, spokenLabel: "15 minutes ago"),
        CrownValuePreset("30m", value: 30, spokenLabel: "30 minutes ago"),
        CrownValuePreset("1h", value: 60, spokenLabel: "1 hour ago"),
        CrownValuePreset("2h", value: 120, spokenLabel: "2 hours ago"),
    ]

    /// Presets for "minutes from now" (reminders).
    static let reminderMinutesAhead: [CrownValuePreset] = [
        CrownValuePreset("5m", value: 5, spokenLabel: "In 5 minutes"),
        CrownValuePreset("15m", value: 15, spokenLabel: "In 15 minutes"),
        CrownValuePreset("30m", value: 30, spokenLabel: "In 30 minutes"),
        CrownValuePreset("1h", value: 60, spokenLabel: "In 1 hour"),
        CrownValuePreset("2h", value: 120, spokenLabel: "In 2 hours"),
        CrownValuePreset("4h", value: 240, spokenLabel: "In 4 hours"),
        CrownValuePreset("1d", value: 1440, spokenLabel: "In 1 day"),
    ]
}

// MARK: - Shared text helpers

/// Display strings shared by the Track and Activity Detail screens and their editors.
enum CrownValueText {
    /// Clock time, with a short date ("Dec 20, 11:28 PM") added when it is not today.
    /// The year is only shown when it differs from this year, so the text fits a 40 mm watch.
    static func clock(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day().hour().minute()
        if !calendar.isDate(date, equalTo: Date(), toGranularity: .year) {
            style = style.year()
        }
        return date.formatted(style)
    }

    static func date(minutesAgo: Double) -> Date {
        Date().addingTimeInterval(-minutesAgo * 60)
    }

    /// "Now" for zero, otherwise the clock time that many minutes ago.
    static func timeAgo(minutes: Double) -> String {
        minutes < 0.5 ? "Now" : clock(date(minutesAgo: minutes))
    }

    /// "15m ago", or nil for zero.
    static func agoDetail(minutes: Double) -> String? {
        minutes < 0.5 ? nil : "\(DurationText.short(minutes: minutes)) ago"
    }

    static func spokenTimeAgo(minutes: Double) -> String {
        if minutes < 0.5 { return "Now" }
        return "\(clock(date(minutesAgo: minutes))), \(DurationText.spoken(minutes: minutes)) ago"
    }

    static func inDetail(minutes: Double) -> String {
        "in \(DurationText.short(minutes: minutes))"
    }

    static func spokenIn(minutes: Double, dueDate: Date) -> String {
        "\(clock(dueDate)), in \(DurationText.spoken(minutes: minutes))"
    }
}

// MARK: - Editor

/// Full-screen editor for one numeric value driven by the Digital Crown.
///
/// The screen has a single crown target and no vertical scroll view, so the crown always
/// adjusts the value. The value box takes focus when the screen appears, on any tap, and
/// after any button or preset tap. Every value can also be changed without the crown
/// (− / + buttons, presets) and with VoiceOver (swipe up or down).
struct CrownValueEditor: View {
    let title: String
    @Binding var value: Double
    let scale: CrownValueScale
    let presets: [CrownValuePreset]
    let primaryText: (Double) -> String
    let secondaryText: ((Double) -> String?)?
    let spokenValue: (Double) -> String
    let onUserAdjust: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var crownTick: Double = 0
    @FocusState private var isCrownFocused: Bool

    private let cornerRadius: CGFloat = 12

    init(
        title: String,
        value: Binding<Double>,
        scale: CrownValueScale,
        presets: [CrownValuePreset] = [],
        primaryText: @escaping (Double) -> String,
        secondaryText: ((Double) -> String?)? = nil,
        spokenValue: @escaping (Double) -> String,
        onUserAdjust: @escaping () -> Void = {}
    ) {
        self.title = title
        _value = value
        self.scale = scale
        self.presets = presets
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        self.spokenValue = spokenValue
        self.onUserAdjust = onUserAdjust
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                stepButton(
                    systemImage: "minus",
                    accessibilityLabel: "Decrease",
                    isEnabled: scale.canDecrement(value)
                ) {
                    apply(scale.decremented(value))
                }

                valueBox

                stepButton(
                    systemImage: "plus",
                    accessibilityLabel: "Increase",
                    isEnabled: scale.canIncrement(value)
                ) {
                    apply(scale.incremented(value))
                }
            }

            if !presets.isEmpty {
                presetStrip
            }
        }
        .padding(.horizontal, 2)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "checkmark")
                }
                .accessibilityLabel("Done")
            }
        }
        .onAppear {
            syncCrownToValue()
        }
        .task {
            isCrownFocused = true
        }
        .onChange(of: value) { _, _ in
            syncCrownToValue()
        }
        .onChange(of: crownTick) { _, newTick in
            handleCrownChange(newTick)
        }
    }

    // MARK: Value box

    private var valueBox: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        return VStack(spacing: 2) {
            // Non-colour focus cue: crown glyph when the crown is live, tap glyph when not.
            Image(systemName: isCrownFocused ? "digitalcrown.arrow.clockwise" : "hand.tap")
                .font(.caption2)
                .foregroundStyle(isCrownFocused ? Color.green : Color.secondary)
                .accessibilityHidden(true)

            Text(primaryText(value))
                .font(.title3)
                .fontWeight(.semibold)
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .lineLimit(2)
                // The box is narrow on a 40 mm watch; at accessibility text sizes shrink
                // further rather than truncate "11:20 AM" to "11:20…".
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.3 : 0.5)

            if let secondaryText, let detail = secondaryText(value) {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .background(shape.fill(Color.gray.opacity(0.2)))
        .overlay(
            shape.strokeBorder(
                isCrownFocused ? Color.green : Color.gray.opacity(0.5),
                lineWidth: isCrownFocused ? 3 : 1
            )
        )
        .contentShape(shape)
        .focusable(true)
        .focused($isCrownFocused)
        .digitalCrownRotation(
            $crownTick,
            from: 0,
            through: Double(scale.maxTick),
            by: 1,
            sensitivity: .medium,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
        .onTapGesture {
            isCrownFocused = true
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: isCrownFocused)
        .sensoryFeedback(trigger: isCrownFocused) { _, focused in
            focused ? .selection : nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(spokenValue(value))
        .accessibilityHint("Turn the Digital Crown, or swipe up or down to adjust.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                apply(scale.incremented(value))
            case .decrement:
                apply(scale.decremented(value))
            @unknown default:
                break
            }
        }
    }

    // MARK: Buttons

    private func stepButton(
        systemImage: String,
        accessibilityLabel: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            isCrownFocused = true
        } label: {
            Image(systemName: systemImage)
                .font(.body)
                .fontWeight(.semibold)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.gray.opacity(0.3)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(accessibilityLabel)
    }

    private var presetStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(presets) { preset in
                    let isSelected = abs(value - preset.value) < 0.001
                    Button {
                        apply(preset.value)
                        isCrownFocused = true
                    } label: {
                        Text(preset.label)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(isSelected ? Color.green.opacity(0.35) : Color.gray.opacity(0.3))
                            )
                            .overlay(
                                Capsule().strokeBorder(isSelected ? Color.green : Color.clear, lineWidth: 1.5)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(preset.spokenLabel)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: Value handling

    /// Applies a user-initiated change and reports it.
    private func apply(_ newValue: Double) {
        guard abs(newValue - value) > 0.000_001 else { return }
        value = newValue
        onUserAdjust()
    }

    /// Moves the crown to the tick the current value sits on, without changing the value.
    private func syncCrownToValue() {
        let tick = Double(scale.nearestTick(forValue: value))
        if crownTick != tick {
            crownTick = tick
        }
    }

    /// Writes a new value only when the crown has moved off the value's own tick, so
    /// opening the editor or syncing the crown never alters an off-grid value.
    private func handleCrownChange(_ newTick: Double) {
        let tick = Int(newTick.rounded())
        guard tick != scale.nearestTick(forValue: value) else { return }
        apply(scale.value(forTick: tick))
    }
}

// MARK: - Summary row

/// Row label that summarises a value and opens its editor.
struct ValueSummaryRow: View {
    let title: String
    let systemImage: String
    let value: String
    var detail: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: systemImage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Text(value)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                if let detail {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            Image(systemName: "chevron.right")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens an editor")
    }
}

// MARK: - Notes row

/// Notes field for the Track and Activity Detail forms, titled like `ValueSummaryRow` so the
/// row still says what it is once the placeholder is replaced by text.
struct NotesRow: View {
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Notes", systemImage: "note.text")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            // Plain style insets the input well within the row, instead of running it into
            // the row's edges below the title.
            TextField("Optional", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(2 ... 4)
                .accessibilityLabel("Notes")
        }
    }
}

private struct CrownValueEditorPreviewHost: View {
    @State private var minutes: Double = 15

    var body: some View {
        NavigationStack {
            CrownValueEditor(
                title: "Time",
                value: $minutes,
                scale: .minutesAgo,
                presets: CrownValuePreset.minutesAgo,
                primaryText: { CrownValueText.timeAgo(minutes: $0) },
                secondaryText: { CrownValueText.agoDetail(minutes: $0) },
                spokenValue: { CrownValueText.spokenTimeAgo(minutes: $0) }
            )
        }
    }
}

#Preview {
    CrownValueEditorPreviewHost()
}
