import SwiftUI
import PhotosUI

struct LivePhotoPreview: UIViewRepresentable {
    let imageURL: URL
    let videoURL: URL

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ uiView: PHLivePhotoView, context: Context) {
        let resources = [imageURL, videoURL]
        PHLivePhoto.request(
            withResourceFileURLs: resources,
            placeholderImage: nil,
            targetSize: .zero,
            contentMode: .aspectFill
        ) { livePhoto, info in
            let isDegraded = (info[PHLivePhotoInfoIsDegradedKey] as? Bool) ?? false
            if let livePhoto, !isDegraded {
                DispatchQueue.main.async {
                    uiView.livePhoto = livePhoto
                    uiView.startPlayback(with: .full)
                }
            }
        }
    }
}
