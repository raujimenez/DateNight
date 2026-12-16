import SwiftUI

/// Secure text field bound to one of the Keychain-backed API keys.
struct APIKeyField: View {
    let title: String
    let keyPath: ReferenceWritableKeyPath<APIKeySettings, String>
    @Bindable var apiKeys: APIKeySettings

    var body: some View {
        SecureField(title, text: $apiKeys[dynamicMember: keyPath])
    }
}
