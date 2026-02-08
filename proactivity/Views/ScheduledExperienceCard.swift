//
//  ScheduledExperienceCard.swift
//  proactivity
//
//  Card component for interval/scheduled experiences with processing state visibility
//

import SwiftUI

struct ScheduledExperienceCard: View {
    let experience: Experience
    let processingInfo: ExperienceProcessingInfo?
    let isEnabled: Bool
    let onToggle: () -> Void
    let onRunNow: () -> Void

    private var intervalMinutes: Int? {
        guard let triggerSpec = try? JSONDecoder().decode(TriggerSpec.self, from: experience.triggerJSON) else {
            return nil
        }
        return triggerSpec.intervalMinutes
    }

    private var triggerDescription: String {
        if let minutes = intervalMinutes {
            if minutes == 1 {
                return "Runs every minute"
            } else if minutes == 60 {
                return "Runs every hour"
            } else if minutes > 60 && minutes % 60 == 0 {
                return "Runs every \(minutes / 60) hours"
            } else {
                return "Runs every \(minutes) minutes"
            }
        }
        return "Scheduled"
    }

    private var processingState: ProcessingState {
        processingInfo?.state ?? .idle
    }

    private var canRunNow: Bool {
        isEnabled && processingState != .processing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header row with emoji, title, and enable toggle
            HStack(spacing: 12) {
                Text(experience.img)
                    .font(.title2)

                VStack(alignment: .leading, spacing: 2) {
                    Text(experience.title)
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text(triggerDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { isEnabled },
                    set: { _ in onToggle() }
                ))
                .labelsHidden()
                .tint(.green)
            }

            // Processing state indicator
            HStack(spacing: 8) {
                switch processingState {
                case .processing:
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Processing...")
                        .font(.subheadline)
                        .foregroundStyle(.orange)

                case .completed:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    if let generatedAt = processingInfo?.generatedAt {
                        Text("Updated \(generatedAt.formatted(.relative(presentation: .named)))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Completed")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                case .failed:
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text("Failed - will retry")
                        .font(.subheadline)
                        .foregroundStyle(.red)

                case .idle:
                    if isEnabled {
                        Image(systemName: "clock")
                            .foregroundStyle(.secondary)
                        Text("Waiting for next run")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "pause.circle")
                            .foregroundStyle(.secondary)
                        Text("Disabled")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()
            }

            HStack {
                Spacer()
                Button(action: onRunNow) {
                    Text(processingState == .processing ? "Running..." : "Run now")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(canRunNow ? Color.black : Color.gray, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(!canRunNow)
            }

            // Show last result preview if available
            if let result = processingInfo?.lastResult, processingState == .completed {
                Text(result.prefix(150) + (result.count > 150 ? "..." : ""))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .padding(.top, 4)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

#Preview {
    VStack(spacing: 16) {
        // Note: Preview requires mock data
        Text("ScheduledExperienceCard Preview")
            .font(.headline)
    }
    .padding()
}
