import SwiftUI

/// One installed module in the launcher grid: symbol, name, an enable switch,
/// and a compact Run menu listing its actions.
public struct ModuleTile: View {
    private let name: String
    private let symbol: String
    private let isOn: Binding<Bool>
    private let actions: [HubModel.ActionRow]
    private let onRun: (String) -> Void

    public init(
        name: String,
        symbol: String,
        isOn: Binding<Bool>,
        actions: [HubModel.ActionRow] = [],
        onRun: @escaping (String) -> Void = { _ in }
    ) {
        self.name = name
        self.symbol = symbol
        self.isOn = isOn
        self.actions = actions
        self.onRun = onRun
    }

    public var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .regular))
                .frame(height: 28)
            Text(name)
                .font(.caption)
                .lineLimit(1)
            Toggle(name, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            if !actions.isEmpty {
                Menu {
                    ForEach(actions) { action in
                        Button {
                            onRun(action.id)
                        } label: {
                            Label(action.title, systemImage: action.symbol)
                        }
                        .disabled(!action.isRunnable)
                    }
                } label: {
                    Label("Run", systemImage: "play.fill")
                        .font(.caption)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .controlSize(.mini)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .opacity(isOn.wrappedValue ? 1 : 0.55)
        .accessibilityElement(children: .contain)
    }
}
