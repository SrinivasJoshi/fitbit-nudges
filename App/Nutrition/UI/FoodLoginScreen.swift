import SwiftUI

/// One password, once per iPhone. Logging in signs out every other device.
struct FoodLoginScreen: View {
    let session: FoodSession
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "lock").font(.system(size: 28, weight: .semibold)).foregroundStyle(Tone.moss)
                .frame(width: 64, height: 64)
                .background(Tone.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .frame(maxWidth: .infinity)
            Text("Food log").font(.system(size: 28, weight: .bold)).foregroundStyle(Tone.ink)
                .frame(maxWidth: .infinity).padding(.top, 8)
            Text("Log in once. This iPhone stays signed in.").foregroundStyle(Tone.ink2)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.bottom, 18)
            Text("Password").font(.subheadline.weight(.semibold)).foregroundStyle(Tone.ink2).padding(.horizontal, 6)
            SecureField("", text: $password)
                .font(.title3).textContentType(.password).submitLabel(.go).focused($focused)
                .onSubmit(logIn)
                .padding(.horizontal, 18).frame(height: 56)
                .background(Tone.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(error == nil ? Color.clear : Tone.signal, lineWidth: 1.5))
            Spacer()
            VStack(alignment: .trailing, spacing: 10) {
                if let error { Text(error).font(.subheadline).foregroundStyle(Tone.signal) }
                PillButton(title: "Log in", prominent: true, busy: busy, action: logIn)
                    .disabled(password.isEmpty || busy)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 24).padding(.top, 120).padding(.bottom, 24)
        .screenBackground()
        .onAppear { focused = true }
    }

    private func logIn() {
        guard !password.isEmpty, !busy else { return }
        busy = true; error = nil
        Task {
            do { try await session.signIn(password: password) }
            catch { self.error = APIError.message(for: error) }
            busy = false
        }
    }
}
