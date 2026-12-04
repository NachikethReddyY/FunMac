import SwiftUI

/// The Permissions page: every macOS permission the app uses, with its status and a shortcut to System Settings.
struct PermissionsPage: View {
    var body: some View {
        ScrollView {
            PermissionsPanelView(checker: SystemPermissionChecker())
                .padding(20)
        }
        .navigationTitle("Permissions")
    }
}
