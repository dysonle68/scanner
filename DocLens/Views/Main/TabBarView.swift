import SwiftUI

/// Custom frosted-glass floating bottom tab bar with a raised center Scan CTA button.
struct TabBarView: View {
    @Binding var selectedTab: AppTab
    let onScanTap: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            tabButton(.documents)

            Spacer()

            // Raised Center Scan CTA
            Button {
                HapticService.impact(.medium)
                onScanTap()
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [DocLensTheme.primary, DocLensTheme.primaryDark],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 60, height: 60)
                        .shadow(color: DocLensTheme.primary.opacity(0.45), radius: 10, y: 5)
                    Image(systemName: "doc.viewfinder")
                        .font(.system(size: 25, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .offset(y: -14)
            .accessibilityLabel("Scan Document")

            Spacer()

            tabButton(.tools)
            tabButton(.profile)
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.12), radius: 18, y: 6)
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.6)
                )
        )
        .padding(.horizontal, 18)
        .padding(.bottom, 6)
    }

    private func tabButton(_ tab: AppTab) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                selectedTab = tab
            }
            HapticService.selection()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: isSelected ? "\(tab.iconName).fill" : tab.iconName)
                    .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                Text(tab.title)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? DocLensTheme.primary : .secondary)
            .frame(minWidth: 62, minHeight: 44)
        }
    }
}
