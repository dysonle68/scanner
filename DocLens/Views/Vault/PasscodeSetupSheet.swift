import SwiftUI

/// 4-digit PIN passcode creation or verification modal used by the Encrypted Vault.
struct PasscodeSetupSheet: View {
    enum Mode {
        case create
        case verify
    }

    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    let onSuccess: () -> Void

    @State private var enteredPIN: String = ""
    @State private var firstPIN: String?
    @State private var errorMessage: String?

    private let maxDigits = 4

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()

                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(DocLensTheme.vaultAccent)

                VStack(spacing: 6) {
                    Text(headerTitle)
                        .font(.title2.bold())
                    Text(errorMessage ?? headerSubtitle)
                        .font(.subheadline)
                        .foregroundStyle(errorMessage != nil ? .red : .secondary)
                        .multilineTextAlignment(.center)
                }

                // PIN Dots
                HStack(spacing: 20) {
                    ForEach(0..<maxDigits, id: \.self) { idx in
                        Circle()
                            .fill(idx < enteredPIN.count ? DocLensTheme.vaultAccent : Color.clear)
                            .frame(width: 16, height: 16)
                            .overlay(Circle().stroke(DocLensTheme.vaultAccent, lineWidth: 2))
                    }
                }
                .padding(.vertical, 6)

                // Numeric Keypad
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 16) {
                    ForEach(1...9, id: \.self) { digit in
                        keypadButton("\(digit)") { appendDigit("\(digit)") }
                    }
                    Spacer()
                    keypadButton("0") { appendDigit("0") }
                    Button {
                        if !enteredPIN.isEmpty {
                            enteredPIN.removeLast()
                            HapticService.selection()
                        }
                    } label: {
                        Image(systemName: "delete.left")
                            .font(.title2)
                            .foregroundStyle(.primary)
                            .frame(width: 72, height: 72)
                    }
                }
                .padding(.horizontal, 44)

                Spacer()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private var headerTitle: String {
        switch mode {
        case .create: return firstPIN == nil ? "Set Vault PIN" : "Confirm Vault PIN"
        case .verify: return "Enter Vault PIN"
        }
    }

    private var headerSubtitle: String {
        switch mode {
        case .create: return firstPIN == nil ? "Choose a 4-digit passcode for fallback unlock." : "Re-enter your 4-digit passcode."
        case .verify: return "Unlock your AES-GCM encrypted documents."
        }
    }

    private func keypadButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.title.weight(.medium))
                .foregroundStyle(.primary)
                .frame(width: 72, height: 72)
                .background(Color(.secondarySystemGroupedBackground), in: Circle())
        }
    }

    private func appendDigit(_ digit: String) {
        guard enteredPIN.count < maxDigits else { return }
        errorMessage = nil
        enteredPIN.append(digit)
        HapticService.selection()

        if enteredPIN.count == maxDigits {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                evaluatePIN()
            }
        }
    }

    private func evaluatePIN() {
        switch mode {
        case .create:
            if let first = firstPIN {
                if enteredPIN == first {
                    try? VaultCryptoService.shared.setPasscode(enteredPIN)
                    HapticService.notify(.success)
                    onSuccess()
                    dismiss()
                } else {
                    errorMessage = "PINs didn't match. Try again."
                    firstPIN = nil
                    enteredPIN = ""
                    HapticService.notify(.error)
                }
            } else {
                firstPIN = enteredPIN
                enteredPIN = ""
            }
        case .verify:
            if VaultCryptoService.shared.verifyPasscode(enteredPIN) {
                HapticService.notify(.success)
                onSuccess()
                dismiss()
            } else {
                errorMessage = "Incorrect PIN. Please try again."
                enteredPIN = ""
                HapticService.notify(.error)
            }
        }
    }
}
