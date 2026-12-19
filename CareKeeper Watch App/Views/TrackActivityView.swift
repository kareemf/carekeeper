import CoreLocation
import SwiftUI

/// TrackActivityView rebuilt with optimistic UI and snapshots
/// Key changes:
/// - Uses snapshots instead of SwiftData models
/// - Optimistic UI: shows activity immediately, syncs in background
/// - WatchDataProvider handles CloudKit operations
/// - No SwiftData access
struct TrackActivityView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var dataProvider: WatchDataProvider

    let careeSnapshot: CareeSnapshot
    let activityTypeSnapshot: ActivityTypeSnapshot

    @State private var notes: String = ""
    @State private var quantity: Double = 0
    @State private var includeLocation: Bool = false
    /// Minutes before now. 0 means "Now".
    @State private var minutesAgo: Double = 0
    @State private var reminderEnabled: Bool = false
    @State private var reminderMinutesAhead: Double = 5
    @State private var isSaving = false
    @State private var showSuccessToast = false
    @State private var error: Error?

    @StateObject private var locationManager = LocationManager()

    var body: some View {
        List {
            saveButton

            if activityTypeSnapshot.hasQuantity {
                quantityRow
            }

            timeRow

            if activityTypeSnapshot.hasLocation {
                locationRows
            }

            reminderRows

            TextField("Optional notes", text: $notes, axis: .vertical)
                .lineLimit(2 ... 4)
        }
        .navigationTitle(activityTypeSnapshot.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    dismiss()
                }
                .disabled(isSaving)
            }
        }
        .overlay(alignment: .center) {
            if showSuccessToast {
                successToast
            }
        }
        .errorAlert($error)
    }

    // MARK: - Computed Properties

    private var quantityTitle: String {
        NSLocalizedString("Quantity", comment: "Watch quantity row title")
    }

    private func quantityText(_ value: Double) -> String {
        let number = String(format: "%.1f", value)
        if let unit = activityTypeSnapshot.quantityUnit, !unit.isEmpty {
            return "\(number) \(unit)"
        }
        return number
    }

    private func reminderDueDate(minutesAhead: Double) -> Date {
        let minutes = CrownValueScale.reminderMinutesAhead.clamp(minutesAhead)
        return Date().addingTimeInterval(minutes * 60).roundedDownToMinute()
    }

    // MARK: - View Components

    private var successToast: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundColor(.green)

            Text("Saved!")
                .font(.headline)
        }
        .padding(24)
        .background(
            Color.black.opacity(0.85)
                .cornerRadius(16)
        )
        .transition(.scale.combined(with: .opacity))
    }

    private var saveButton: some View {
        Button(action: saveActivity) {
            Group {
                if isSaving {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                } else {
                    Text("Save")
                        .font(.title3)
                        .fontWeight(.semibold)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(.green)
        .disabled(isSaving)
        .listRowBackground(Color.clear)
    }

    private var quantityRow: some View {
        NavigationLink {
            CrownValueEditor(
                title: quantityTitle,
                value: $quantity,
                scale: .quantity,
                primaryText: { quantityText($0) },
                spokenValue: { quantityText($0) }
            )
        } label: {
            ValueSummaryRow(
                title: quantityTitle,
                systemImage: "number",
                value: quantityText(quantity)
            )
        }
    }

    private var timeRow: some View {
        NavigationLink {
            CrownValueEditor(
                title: "Time",
                value: $minutesAgo,
                scale: .minutesAgo,
                presets: CrownValuePreset.minutesAgo,
                primaryText: { CrownValueText.timeAgo(minutes: $0) },
                secondaryText: { CrownValueText.agoDetail(minutes: $0) },
                spokenValue: { CrownValueText.spokenTimeAgo(minutes: $0) }
            )
        } label: {
            ValueSummaryRow(
                title: "Time",
                systemImage: "clock",
                value: CrownValueText.timeAgo(minutes: minutesAgo),
                detail: CrownValueText.agoDetail(minutes: minutesAgo)
            )
        }
    }

    @ViewBuilder
    private var locationRows: some View {
        Toggle(isOn: $includeLocation) {
            Label("Location", systemImage: "location")
        }
        .onChange(of: includeLocation) { _, enabled in
            if enabled {
                locationManager.requestLocation()
            }
        }

        if includeLocation {
            Group {
                if locationManager.location != nil {
                    Text("📍 Location captured")
                        .foregroundColor(.green)
                } else if locationManager.isUpdating {
                    HStack {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text("Getting location...")
                    }
                } else if locationManager.authorizationStatus == .denied {
                    Text("Location access denied")
                        .foregroundColor(.red)
                } else {
                    Text("Tap to request location")
                        .foregroundColor(.secondary)
                }
            }
            .font(.caption)
        }
    }

    @ViewBuilder
    private var reminderRows: some View {
        Toggle(isOn: $reminderEnabled) {
            Label("Reminder", systemImage: "bell")
        }
        .onChange(of: reminderEnabled) { _, newValue in
            if newValue {
                reminderMinutesAhead = defaultReminderMinutes()
            }
        }

        if reminderEnabled {
            NavigationLink {
                CrownValueEditor(
                    title: "Reminder",
                    value: $reminderMinutesAhead,
                    scale: .reminderMinutesAhead,
                    presets: CrownValuePreset.reminderMinutesAhead,
                    primaryText: { CrownValueText.clock(reminderDueDate(minutesAhead: $0)) },
                    secondaryText: { CrownValueText.inDetail(minutes: $0) },
                    spokenValue: { CrownValueText.spokenIn(minutes: $0, dueDate: reminderDueDate(minutesAhead: $0)) }
                )
            } label: {
                ValueSummaryRow(
                    title: "Remind me",
                    systemImage: "bell.badge",
                    value: CrownValueText.clock(reminderDueDate(minutesAhead: reminderMinutesAhead)),
                    detail: CrownValueText.inDetail(minutes: reminderMinutesAhead)
                )
            }
        }
    }

    private func clampedReminderDueDate() -> Date {
        reminderDueDate(minutesAhead: reminderMinutesAhead)
    }

    private func defaultReminderMinutes() -> Double {
        CrownValueScale.reminderMinutesAhead.clamp(5)
    }

    @MainActor
    private func attachReminderMetadata(to activity: inout ActivitySnapshot) async throws {
        let scheduler = ReminderScheduler.shared
        let authorized = await scheduler.ensureAuthorization()
        guard authorized else {
            throw ReminderPermissionError(platform: .watch)
        }

        let dueDate = clampedReminderDueDate()
        let result = try await scheduler.scheduleReminder(
            careeName: careeSnapshot.name,
            activityTypeName: activityTypeSnapshot.name,
            dueDate: dueDate,
            note: activity.notes
        )

        activity.reminderIdentifier = result.identifier
        activity.reminderDueDate = result.dueDate
        activity.reminderSourceRawValue = ReminderSource.current.rawValue
    }

    // MARK: - Actions

    private func saveActivity() {
        guard !isSaving else { return }

        isSaving = true

        Task {
            let dateTime = minutesAgo > 0 ? Date().addingTimeInterval(-minutesAgo * 60) : Date()
            let activityQuantity = activityTypeSnapshot.hasQuantity ? quantity : nil
            let latitude = (includeLocation && activityTypeSnapshot.hasLocation) ? locationManager.location?.coordinate
                .latitude : nil
            let longitude = (includeLocation && activityTypeSnapshot.hasLocation) ? locationManager.location?.coordinate
                .longitude : nil

            var activity = ActivitySnapshot(
                dateTime: dateTime,
                notes: notes.isEmpty ? nil : notes,
                quantity: activityQuantity,
                latitude: latitude,
                longitude: longitude,
                activityTypeID: activityTypeSnapshot.id,
                careeID: careeSnapshot.id
            )

            if reminderEnabled {
                do {
                    try await attachReminderMetadata(to: &activity)
                } catch let permissionError as ReminderPermissionError {
                    await MainActor.run {
                        isSaving = false
                        self.error = permissionError
                    }
                    return
                } catch let appError as AppError {
                    await MainActor.run {
                        isSaving = false
                        self.error = appError
                    }
                    return
                } catch {
                    await MainActor.run {
                        isSaving = false
                        self.error = AppError.saveFailed(error.localizedDescription)
                    }
                    return
                }
            }

            // Track with optimistic UI
            await dataProvider.trackActivity(activity)

            // Show success toast briefly before dismissing
            await MainActor.run {
                isSaving = false
                withAnimation(.easeInOut(duration: 0.3)) {
                    showSuccessToast = true
                }
            }

            // Wait for toast to be visible
            try? await Task.sleep(nanoseconds: 800_000_000) // 0.8 seconds

            // Navigate back to caree detail
            await MainActor.run {
                dismiss()
            }
        }
    }
}

#Preview {
    let careeSnapshot = CareeSnapshot(
        from: PreviewData.sampleCareeWithActivities
    )

    let activityTypeSnapshot = ActivityTypeSnapshot(
        from: PreviewData.sampleCareeWithActivities.sortedActivityTypes.first!,
        careeID: careeSnapshot.id
    )

    return NavigationStack {
        TrackActivityView(
            careeSnapshot: careeSnapshot,
            activityTypeSnapshot: activityTypeSnapshot
        )
        .environmentObject(WatchDataProvider())
    }
}
