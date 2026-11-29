import SwiftUI

/// One module in the launcher grid: symbol, name and an enable switch.
public struct ModuleTile: View {
    private let name: String
    private let symbol: String
    private let isOn: Binding<Bool>

    public init(name: String, symbol: String, isOn: Binding<Bool>) {
        self.name = name
        self.symbol = symbol
        self.isOn = isOn
    }

    public var body: some View {
        VStack(spacing: 8) {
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
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .opacity(isOn.wrappedValue ? 1 : 0.55)
        .accessibilityElement(children: .contain)
    }
}
