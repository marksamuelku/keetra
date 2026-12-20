import SwiftUI

struct CaptureList: View {
  @Bindable var model: CaptureModel

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Keetra")
        .font(.headlineLarge)
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
      List(selection: $model.selection) {
        ForEach(CaptureDay.grouping(model.captures)) { day in
          Section {
            ForEach(day.captures) { capture in
              CaptureRow(capture: capture, isSelected: capture.id == model.selection)
            }
          } header: {
            Text(Self.dayFormatter.string(from: day.start))
              .font(.labelText)
              .foregroundStyle(Color.onSurfaceMuted)
          }
        }
      }
      .scrollContentBackground(.hidden)
      Rectangle().fill(Color.outline).frame(height: 1)
      Button {
        Task { await model.record() }
      } label: {
        Label {
          Text("Record")
        } icon: {
          Circle().fill(Color.recording).frame(width: 10, height: 10)
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(CapsuleButtonStyle(kind: .record))
      .disabled(model.phase != .idle)
      .padding(16)
    }
  }

  private static let dayFormatter = {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.doesRelativeDateFormatting = true
    return formatter
  }()
}

private struct CaptureRow: View {
  let capture: Capture
  let isSelected: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("Untitled capture")
        .font(.headlineMedium)
        .foregroundStyle(Color.onSurface)
      HStack(spacing: 8) {
        Text(capture.startedAt, format: .dateTime.hour().minute())
        Text(capture.audio.summary)
      }
      .font(.mono)
      .foregroundStyle(Color.onSurfaceMuted)
    }
    .padding(10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
    .listRowSeparator(.hidden)
    .listRowBackground(
      RoundedRectangle(cornerRadius: 8).fill(isSelected ? Color.accentContainer : .clear)
        .padding(.horizontal, 8))
  }
}

extension Capture.Audio {
  var summary: String {
    switch self {
    case .saved(let duration?):
      // Rounded before choosing the pattern, so 3599.7 s doesn't become "60:00".
      let seconds = duration.rounded()
      return Duration.seconds(seconds).formatted(
        .time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    case .saved(nil): return "Unknown length"
    case .unfinished: return "Not finished"
    case .missing: return "No audio"
    }
  }
}
