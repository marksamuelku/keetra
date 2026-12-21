import SwiftUI

struct CaptureList: View {
  @Bindable var model: CaptureModel

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Keetra")
        .font(.wordmark)
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
      SearchField(text: Binding(get: { model.query }, set: { model.search($0) }))
        .padding([.horizontal, .bottom], 16)
      if case .failure = model.matches {
        SearchFailure().padding([.horizontal, .bottom], 16)
      }
      List(selection: $model.selection) {
        ForEach(CaptureDay.grouping(model.listedCaptures)) { day in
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
      .overlay(alignment: .top) {
        if model.hasNoMatches {
          Text("No captures match “\(model.query)”")
            .font(.bodySmall)
            .foregroundStyle(Color.onSurfaceMuted)
            .padding(16)
        }
      }
      Rectangle().fill(Color.outline).frame(height: 1)
      SpeechModelStatus(status: model.speech.status) {
        Task { await model.retryTranscripts() }
      }
      .padding([.horizontal, .top], 16)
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
      .buttonStyle(ControlButtonStyle(kind: .secondary))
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

/// Escape clears it, like the system's search fields.
private struct SearchField: View {
  @Binding var text: String
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(Color.onSurfaceMuted)
        .accessibilityHidden(true)
      TextField(
        "Search", text: $text,
        prompt: Text("Search").foregroundStyle(Color.onSurfaceMuted)
      )
      .textFieldStyle(.plain)
      .accessibilityLabel("Search")
      .font(.bodyText)
      .focused($isFocused)
      .onKeyPress(.escape) {
        if text.isEmpty { return .ignored }
        text = ""
        return .handled
      }
      if !text.isEmpty {
        Button {
          text = ""
        } label: {
          Image(systemName: "xmark.circle.fill").accessibilityLabel("Clear search")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Color.onSurfaceMuted)
        .help("Clear search")
      }
    }
    .padding(8)
    .background(Color.surface, in: .rect(cornerRadius: Radius.medium))
    .overlay {
      RoundedRectangle(cornerRadius: Radius.medium).strokeBorder(
        isFocused ? Color(nsColor: .keyboardFocusIndicatorColor) : Color.outline,
        lineWidth: isFocused ? 3 : 1)
    }
  }
}

private struct SearchFailure: View {
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text("Search isn't working").font(.titleText)
        Text("Check that your disk has free space, then search again.")
          .font(.bodySmall)
          .foregroundStyle(Color.onSurfaceMuted)
      }
    }
    // The list below gives up its height first. Otherwise a small window cuts this text off.
    .fixedSize(horizontal: false, vertical: true)
  }
}

private struct CaptureRow: View {
  let capture: Capture
  let isSelected: Bool

  var body: some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Untitled capture")
          .font(.titleText)
          .foregroundStyle(Color.onSurface)
        HStack(spacing: 8) {
          Text(capture.startedAt, format: .dateTime.hour().minute())
          if capture.damagedFiles.isEmpty {
            Text(capture.duration?.timestamp ?? "Unknown length")
          } else {
            // Otherwise the time gets half of the width, and a thumbnail makes this word break.
            Label("Damaged", systemImage: "exclamationmark.triangle").fixedSize()
          }
        }
        .font(.mono)
        .foregroundStyle(Color.onSurfaceMuted)
      }
      Spacer(minLength: 0)
      if let screenshot {
        Thumbnail(image: capture.folder.appending(path: screenshot), width: 40)
      }
    }
    .padding(10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
    .listRowSeparator(.hidden)
    .listRowBackground(
      RoundedRectangle(cornerRadius: Radius.medium).fill(
        isSelected ? Color.accentContainer : .clear
      )
      .padding(.horizontal, 8))
  }

  private var screenshot: String? {
    capture.entries.lazy.compactMap { entry in
      if case .screenshot(let path) = entry.content { path } else { nil }
    }.first
  }
}
