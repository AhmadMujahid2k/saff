import SaffCore
import SwiftUI

/// Calories of every food in Health Buddy, to look up without the computer. Works offline from the last download.
struct FoodView: View {
    enum Order: String, CaseIterable, Identifiable {
        case eaten = "Most eaten", name = "A to Z"
        var id: String { rawValue }
    }

    /// Health Buddy's last download; the list follows it whenever the app or a widget refreshes.
    @AppStorage(HealthBuddy.snapshotKey, store: UserDefaults(suiteName: SaffStore.appGroup)) private var download: Data?
    @State private var foods: [HBFood] = []
    @State private var search = ""
    @State private var order: Order = .eaten
    @State private var error: String?

    private var shown: [HBFood] {
        let found = foods.filter { $0.matches(search) }
        return order == .eaten ? found : found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(shown) { FoodRow(food: $0).listRowBackground(SaffTheme.card) }
                } header: {
                    Picker("Order", selection: $order) {
                        ForEach(Order.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .textCase(nil)
                    .padding(.bottom, 8)
                } footer: {
                    if let error { Text(error) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SaffTheme.background.ignoresSafeArea())
            .overlay {
                if shown.isEmpty {
                    if search.isEmpty {
                        ContentUnavailableView("No foods yet", systemImage: "fork.knife", description: Text("Pull down to download them from Health Buddy."))
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
                }
            }
            .navigationTitle("Food")
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Zinger, biryani, chai…")
            .autocorrectionDisabled()
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await refresh(minAge: 0) }
        }
        .onChange(of: download, initial: true) { foods = HealthBuddy.foods(in: download) }
        // a download from before the food list existed has none, so don't wait for the next one
        .task { await refresh(minAge: foods.isEmpty ? 0 : 60) }
    }

    private func refresh(minAge: TimeInterval) async {
        do {
            try await HealthBuddy.refresh(minAge: minAge)
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = "Showing the last download. \(error.localizedDescription)"
        }
    }
}

struct FoodRow: View {
    let food: HBFood

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(food.name)
                    .font(.subheadline.weight(.medium))
                Text(food.times > 0 ? "\(food.portion) · eaten \(food.times)×" : food.portion)
                    .font(.caption)
                    .foregroundStyle(SaffTheme.secondaryText)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(food.kcal.formatted()).font(.saffNumber(18, weight: .bold))
                    Text("kcal").font(.caption).foregroundStyle(SaffTheme.secondaryText)
                }
                Text("\(food.protein.formatted(.number.precision(.fractionLength(0)))) g protein")
                    .font(.caption)
                    .foregroundStyle(HealthBuddy.brand)
            }
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}
