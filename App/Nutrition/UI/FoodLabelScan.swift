import PhotosUI
import SwiftUI

enum FoodScanSource: Identifiable { case camera, photos; var id: Self { self } }

/// Photo of a nutrition label → POST /label-scans → review in FoodIngredientForm → POST /ingredients.
struct FoodLabelScan: View {
    var source: FoodScanSource = .camera
    var saved: (Ingredient) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @State private var camera = false
    @State private var library = false
    @State private var item: PhotosPickerItem?
    @State private var jpeg: Data?
    @State private var job: Task<Void, Never>?
    @State private var scan: LabelScan?
    @State private var error: String?
    @State private var unreadable = false
    @State private var manual = false

    private var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        if let scan {
            FoodIngredientForm(original: nil, scan: scan, photo: jpeg, saved: saved)
        } else if manual {
            FoodIngredientForm(original: nil, saved: saved)
        } else {
            NavigationStack {
                List { status.frame(maxWidth: .infinity, minHeight: 420).listRowBackground(Color.clear) }
                    .surfaceRows()
                    .navigationTitle("Scan label")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { job?.cancel(); dismiss() } } }
            }
            .fullScreenCover(isPresented: $camera) {
                FoodCamera { image in camera = false; if let image { read(image) } }.ignoresSafeArea()
            }
            .photosPicker(isPresented: $library, selection: $item, matching: .images)
            .onChange(of: item) {
                guard let item else { return }
                self.item = nil
                Task { if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { read(image) } }
            }
            .onAppear(perform: start)
        }
    }

    @ViewBuilder private var status: some View {
        if job != nil {
            ContentUnavailableView {
                Label { Text("Reading the label…") } icon: { ProgressView().controlSize(.large) }
            } description: { Text("Finding values per 100 g") }
        } else if unreadable || error != nil {
            ContentUnavailableView {
                Label(unreadable ? "Couldn’t read that label" : "Couldn’t scan the label", systemImage: "exclamationmark.triangle")
            } description: {
                Text(unreadable ? "Too blurry or cut off." : error ?? "")
            } actions: { actions(retry: !unreadable && jpeg != nil) }
        } else {
            ContentUnavailableView {
                Label("Scan a nutrition label", systemImage: "camera.viewfinder")
            } description: {
                Text("Photograph the table with the values per 100 g.")
            } actions: { actions(retry: false) }
        }
    }

    private func actions(retry: Bool) -> some View {
        VStack(spacing: 10) {
            if retry { PillButton(title: "Retry", symbol: "arrow.clockwise", prominent: true) { upload() } }
            if hasCamera { PillButton(title: jpeg == nil ? "Take photo" : "Retake", symbol: "camera") { camera = true } }
            PillButton(title: "Choose from Photos", symbol: "photo") { library = true }
            PillButton(title: "Enter manually", symbol: "square.and.pencil") { manual = true }
        }
    }

    private func start() {
        guard jpeg == nil, error == nil, job == nil else { return }
        #if AIR_DIAGNOSTICS
        // --food-scan-image <path>: scan that file instead of opening a picker (simulator screenshots).
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "--food-scan-image"), arguments.count > i + 1,
           let image = UIImage(contentsOfFile: arguments[i + 1]) { return read(image) }
        #endif
        if source == .camera && hasCamera { camera = true } else { library = true }
    }

    private func read(_ image: UIImage) {
        jpeg = Self.jpeg(image)
        upload()
    }

    private func upload() {
        guard let jpeg else { error = "Couldn’t use that photo."; return }
        error = nil; unreadable = false
        job = Task {
            do {
                let result = try await FoodAPI.scanLabel(jpeg: jpeg)
                if result.basis == nil { unreadable = true } else { scan = result }
            } catch {
                if case .failed(502, _)? = error as? APIError { unreadable = true }
                self.error = APIError.message(for: error)
            }
            job = nil
        }
    }

    /// ≤ 2048 px on the long side, JPEG ≤ 4 MiB (the server rejects anything bigger).
    static func jpeg(_ image: UIImage) -> Data? {
        let scale = min(1, 2048 / max(image.size.width * image.scale, image.size.height * image.scale))
        let size = CGSize(width: (image.size.width * image.scale * scale).rounded(.down),
                          height: (image.size.height * image.scale * scale).rounded(.down))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return [0.8, 0.6, 0.4].lazy.compactMap { resized.jpegData(compressionQuality: $0) }.first { $0.count <= 4 << 20 }
    }
}

private struct FoodCamera: UIViewControllerRepresentable {
    let picked: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(picked: picked) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let picked: (UIImage?) -> Void
        init(picked: @escaping (UIImage?) -> Void) { self.picked = picked }
        func imagePickerController(_: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picked(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_: UIImagePickerController) { picked(nil) }
    }
}
