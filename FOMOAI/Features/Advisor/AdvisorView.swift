import SwiftUI

struct AdvisorView: View {
    @Environment(AppModel.self) private var model
    @State private var input = ""
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 14) {
                            statusCard
                            autopilotCard(model: model)
                            analysisCard
                            chatSection
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .padding(16)
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: model.chat.count) { _, _ in
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    }
                }

                inputBar
            }
            .background(AppBackground())
            .navigationTitle("AI Copilot")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - Status

    private var statusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.appBG)
                .frame(width: 44, height: 44)
                .background(
                    Circle().fill(
                        LinearGradient(colors: [.lime, .violet], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(model.advisorSource ?? (model.aiConfig.useCloud ? "Cloud AI ready" : "On-device advisor"))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                Text(model.aiConfig.useCloud ? model.aiConfig.model : "Add an API key in Settings for full chat.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                Task { await model.analyzePortfolio() }
            } label: {
                if model.isThinking {
                    ProgressView().controlSize(.small).tint(.lime)
                } else {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.lime)
                }
            }
            .disabled(model.isThinking)
        }
        .card(padding: 13)
    }

    // MARK: - Autopilot

    private func autopilotCard(model: AppModel) -> some View {
        @Bindable var bound = model
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("AI Autopilot")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Text("Rebalances which traders you copy.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer()
                Toggle("", isOn: $bound.aiConfig.autopilotEnabled)
                    .labelsHidden()
                    .tint(.lime)
            }

            if let plan = model.lastPlan {
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                    Text("\(plan.source) · \(Fmt.timeAgo(plan.createdAt))")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.textSecondary.opacity(0.8))
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.cardAlt))
            }

            HStack(spacing: 8) {
                Button {
                    Task { await model.runAutopilot() }
                } label: {
                    HStack(spacing: 6) {
                        if model.isThinking {
                            ProgressView().controlSize(.mini).tint(Color.appBG)
                        } else {
                            Image(systemName: "wand.and.stars")
                        }
                        Text("Run now")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.isThinking || model.traders.isEmpty)

                if model.lastPlan != nil {
                    Button {
                        model.applyLastPlan()
                    } label: {
                        Text("Apply plan")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
        .card()
    }

    // MARK: - Analysis

    @ViewBuilder
    private var analysisCard: some View {
        if let text = model.advisorText {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("BOOK ANALYSIS")
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(Color.textSecondary)
                    Spacer()
                    Pill(text: model.advisorSource ?? "AI", tint: .violet)
                }
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineSpacing(3)
            }
            .card()
        }
    }

    // MARK: - Chat

    private var chatSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.chat.isEmpty {
                Text("Ask about traders, risk, or your copy book.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.textSecondary)

                ForEach(Self.suggestions, id: \.self) { suggestion in
                    Button {
                        send(suggestion)
                    } label: {
                        HStack {
                            Text(suggestion)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.lime)
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.cardAlt)
                        )
                    }
                    .buttonStyle(.plain)
                }
            } else {
                ForEach(model.chat) { message in
                    ChatBubble(message: message)
                }

                if model.isThinking {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.mini).tint(.lime)
                        Text("Thinking…")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.textSecondary)
                        Spacer()
                    }
                }
            }
        }
    }

    private static let suggestions = [
        "Who should I copy right now?",
        "How much risk am I running?",
        "What am I holding?"
    ]

    // MARK: - Input

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("Ask the copilot…", text: $input, axis: .vertical)
                .font(.system(size: 13))
                .lineLimit(1...3)
                .focused($inputFocused)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.card)
                )

            Button {
                send(input)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(Color.appBG)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color.lime))
            }
            .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || model.isThinking)
            .opacity(input.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.appBG.opacity(0.95))
    }

    private func send(_ text: String) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        input = ""
        inputFocused = false
        Task { await model.ask(message) }
    }
}

private struct ChatBubble: View {
    var message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 36) }

            Text(message.text)
                .font(.system(size: 13))
                .foregroundStyle(message.role == .user ? Color.appBG : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(message.role == .user ? Color.lime : Color.card)
                )
                .textSelection(.enabled)

            if message.role == .assistant { Spacer(minLength: 36) }
        }
    }
}
