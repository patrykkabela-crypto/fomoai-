import SwiftUI

struct AISettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var revealKey = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                cloudCard(model: model)

                if model.aiConfig.useCloud {
                    credentialsCard(model: model)
                }

                autopilotCard(model: model)
                infoCard
            }
            .padding(16)
        }
        .background(AppBackground())
        .scrollIndicators(.hidden)
        .navigationTitle("AI provider")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func cloudCard(model: AppModel) -> some View {
        @Bindable var bound = model
        return VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $bound.aiConfig.useCloud) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Use cloud AI")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    Text("OpenAI-compatible chat completions API.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .tint(.lime)

            Text("Without a key, the copilot runs a deterministic on-device advisor that ranks traders, reviews exposure, and suggests risk limits. No data leaves the device.")
                .font(.system(size: 10))
                .foregroundStyle(Color.textSecondary)
        }
        .card()
    }

    private func credentialsCard(model: AppModel) -> some View {
        @Bindable var bound = model
        return VStack(alignment: .leading, spacing: 12) {
            Text("CONNECTION")
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Color.textSecondary)

            fieldLabel("BASE URL")
            TextField("https://api.openai.com/v1", text: $bound.aiConfig.baseURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .font(.system(size: 12, design: .monospaced))
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 11).fill(Color.cardAlt))

            fieldLabel("MODEL")
            TextField("gpt-4o-mini", text: $bound.aiConfig.model)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 12, design: .monospaced))
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 11).fill(Color.cardAlt))

            fieldLabel("API KEY")
            HStack(spacing: 8) {
                Group {
                    if revealKey {
                        TextField("sk-…", text: $bound.aiKey)
                    } else {
                        SecureField("sk-…", text: $bound.aiKey)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 12, design: .monospaced))

                Button {
                    revealKey.toggle()
                } label: {
                    Image(systemName: revealKey ? "eye.slash" : "eye")
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 11).fill(Color.cardAlt))

            Text("Any OpenAI-compatible endpoint works (OpenAI, OpenRouter, Groq, a local proxy). The key is stored in the Keychain.")
                .font(.system(size: 10))
                .foregroundStyle(Color.textSecondary)
        }
        .card()
    }

    private func autopilotCard(model: AppModel) -> some View {
        @Bindable var bound = model
        return VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $bound.aiConfig.autopilotEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("AI Autopilot")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    Text("Ranks traders and rebalances the copy book every 12 hours.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .tint(.lime)

            Text("Autopilot only changes which traders you follow and their weights. It never bypasses your position, exposure, or daily loss limits.")
                .font(.system(size: 10))
                .foregroundStyle(Color.textSecondary)
        }
        .card()
    }

    private var infoCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "brain.head.profile")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.violet)

            Text("The advisor can analyse your book, explain copy events, and propose allocations. It cannot place orders on its own — the copy engine does, using the rules you set.")
                .font(.system(size: 10))
                .foregroundStyle(Color.textSecondary)
                .lineSpacing(2)
        }
        .card(padding: 12)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .tracking(0.7)
            .foregroundStyle(Color.textSecondary)
    }
}
