import SwiftUI

struct TradersView: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var filter = "All"

    private var strategies: [String] {
        ["All"] + Array(Set(model.traders.map(\.strategy))).sorted()
    }

    private var filtered: [Trader] {
        model.traders.filter { trader in
            let matchesFilter = filter == "All" || trader.strategy == filter
            let query = search.trimmingCharacters(in: .whitespaces)
            let matchesSearch = query.isEmpty
                || trader.name.localizedCaseInsensitiveContains(query)
                || trader.handle.localizedCaseInsensitiveContains(query)
                || trader.symbols.contains(query.uppercased())
            return matchesFilter && matchesSearch
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    searchBar
                    chips

                    if model.traders.isEmpty {
                        EmptyStateView(
                            icon: "person.2.slash",
                            title: "No traders loaded",
                            message: model.connectorMode == .hyperliquid
                                ? "Open Settings → FOMO Connect → FOMO Wallets and add a trader's 0x address."
                                : "Open Settings → FOMO Connect and pick a data source."
                        )
                    } else if filtered.isEmpty {
                        EmptyStateView(
                            icon: "magnifyingglass",
                            title: "No matches",
                            message: "Try a different name, handle, or ticker."
                        )
                    } else {
                        ForEach(filtered) { trader in
                            NavigationLink(value: trader) {
                                TraderCard(trader: trader)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(AppBackground())
            .scrollIndicators(.hidden)
            .navigationTitle("Traders")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: Trader.self) { trader in
                TraderDetailView(trader: trader)
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.textSecondary)

            TextField("Search name, handle, or ticker", text: $search)
                .font(.system(size: 14))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.textSecondary)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.card)
        )
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(strategies, id: \.self) { strategy in
                    Button {
                        filter = strategy
                    } label: {
                        Text(strategy)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(filter == strategy ? Color.appBG : Color.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(filter == strategy ? Color.lime : Color.card)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Card

struct TraderCard: View {
    @Environment(AppModel.self) private var model
    var trader: Trader

    var body: some View {
        VStack(spacing: 11) {
            HStack(spacing: 12) {
                GradientAvatar(name: trader.name, size: 46)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(trader.name)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Text(trader.handle)
                            .font(.system(size: 10))
                            .foregroundStyle(Color.textSecondary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 5) {
                        Pill(text: trader.strategy, tint: .violet)
                        Pill(text: "Risk \(trader.riskScore)", tint: trader.riskTint)
                        if model.isFollowing(trader.id) {
                            Pill(text: "Copying", tint: .lime)
                        }
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(Fmt.percent(trader.ytdReturn))
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(trader.ytdReturn >= 0 ? Color.positive : Color.negative)
                    Text("YTD")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.textSecondary)
                }
            }

            HStack(alignment: .bottom, spacing: 10) {
                SparklineView(
                    values: trader.sparkline,
                    tint: trader.ytdReturn >= 0 ? .lime : .negative
                )

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(Int((trader.winRate * 100).rounded()))% win rate")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.textSecondary)
                    if trader.source == .hyperliquid {
                        Text("\(Fmt.compactMoney(trader.accountValue ?? 0)) account")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.textSecondary)
                    } else {
                        Text("\(trader.followers.formatted()) followers")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                .frame(width: 118, alignment: .trailing)
            }
        }
        .card()
    }
}
