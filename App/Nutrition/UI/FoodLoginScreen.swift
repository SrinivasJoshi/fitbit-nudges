import SwiftUI

/// One password, once per iPhone. Logging in signs out every other device.
struct FoodLoginScreen: View {
    let session: FoodSession
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var lockedUntil: Date?   // after a 429: "Log in" stays grey until then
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
                PillButton(title: "Log in", prominent: lockedUntil == nil, busy: busy, action: logIn)
                    .disabled(password.isEmpty || busy || lockedUntil != nil)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 24).padding(.top, 120).padding(.bottom, 24)
        .screenBackground()
        .onAppear {
            focused = true
            #if AIR_DIAGNOSTICS
            // --food-locked: the state after a 429, for simulator screenshots.
            if ProcessInfo.processInfo.arguments.contains("--food-locked") {
                password = "x"; error = "too many wrong attempts, try again in 15 minutes"; lockedUntil = .now + 900
            }
            #endif
        }
        .task(id: lockedUntil) {
            guard let lockedUntil else { return }
            try? await Task.sleep(for: .seconds(lockedUntil.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            self.lockedUntil = nil; error = nil
        }
    }

    private func logIn() {
        guard !password.isEmpty, !busy, lockedUntil == nil else { return }
        busy = true; error = nil
        Task {
            do { try await session.signIn(password: password) }
            catch {
                self.error = APIError.message(for: error)
                if let wait = (error as? APIError)?.lockout { lockedUntil = .now + wait }
            }
            busy = false
        }
    }
}
