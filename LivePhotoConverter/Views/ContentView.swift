import SwiftUI
import PhotosUI
import Photos

struct ContentView: View {
    @State private var viewModel = ConversionViewModel()
    @State private var showPermissionAlert = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if viewModel.showSuccess {
                    successContent
                } else if viewModel.showTrimmer {
                    trimmerContent
                } else {
                    selectionContent
                }
            }
            .navigationTitle(String(localized: "app.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if viewModel.showTrimmer {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button {
                            viewModel.reset()
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                    }
                }
            }
            .alert(String(localized: "error.title"), isPresented: .init(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )) {
                Button(String(localized: "error.ok"), role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .alert(String(localized: "permission.title"), isPresented: $showPermissionAlert) {
                Button(String(localized: "permission.openSettings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                Button(String(localized: "permission.cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "permission.message"))
            }
            .overlay {
                if viewModel.isLoading {
                    loadingOverlay
                }
                if viewModel.isConverting {
                    convertingOverlay
                }
            }
            .task {
                await checkPhotoAccess()
            }
        }
    }

    // MARK: - Photo Permission

    private func checkPhotoAccess() async {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        switch status {
        case .notDetermined:
            let result = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            if result == .denied || result == .restricted {
                showPermissionAlert = true
            }
        case .denied, .restricted:
            showPermissionAlert = true
        default:
            break
        }
    }

    // MARK: - Selection Screen

    private var selectionContent: some View {
        VStack(spacing: 32) {
            Spacer()

            Image(systemName: "livephoto")
                .font(.system(size: 80))
                .foregroundStyle(.tint)

            Text(String(localized: "selection.subtitle"))
                .font(.headline)
                .foregroundStyle(.secondary)

            PhotosPicker(
                selection: $viewModel.selectedItem,
                matching: .videos,
                photoLibrary: .shared()
            ) {
                Label(String(localized: "selection.button"), systemImage: "video.badge.plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal)
            .onChange(of: viewModel.selectedItem) {
                Task { await viewModel.onVideoSelected() }
            }

            Spacer()
            Spacer()
        }
    }

    // MARK: - Loading Overlay (blur + circular progress)

    private var loadingOverlay: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.2), lineWidth: 6)
                        .frame(width: 70, height: 70)

                    Circle()
                        .trim(from: 0, to: viewModel.loadProgress)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .frame(width: 70, height: 70)
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.35), value: viewModel.loadProgress)

                    Text("\(Int(viewModel.loadProgress * 100))%")
                        .font(.system(size: 16, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                }

                Text(viewModel.loadProgress < 0.5
                     ? String(localized: "loading.video")
                     : String(localized: "loading.thumbnails"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(32)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        }
        .transition(.opacity)
    }

    // MARK: - Trimmer Screen

    private var trimmerContent: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Video preview player
                if let videoURL = viewModel.videoURL {
                    VideoPreviewPlayer(
                        url: videoURL,
                        startTime: viewModel.trimStart,
                        endTime: viewModel.trimEnd
                    )
                    .padding(.horizontal)
                    .padding(.top, 8)
                }

                Text(String(localized: "trimmer.title"))
                    .font(.title3.bold())
                    .padding(.top)

                Text(String(format: String(localized: "trimmer.range"),
                            viewModel.trimStart,
                            viewModel.trimEnd,
                            viewModel.selectedDuration))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)

                VideoTrimmerView(
                    thumbnails: viewModel.thumbnails,
                    duration: viewModel.videoDuration,
                    startTime: $viewModel.trimStart,
                    endTime: $viewModel.trimEnd
                )
                .padding(.horizontal)

                // Key frame selector
                keyFrameSelector

                qualityPicker

                Button {
                    Task { await viewModel.convert() }
                } label: {
                    Label(String(localized: "convert.button"), systemImage: "livephoto")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal)
                .padding(.bottom, 32)
            }
        }
    }

    // MARK: - Key Frame Selector

    private var keyFrameSelector: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "keyframe.title"))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                // Thumbnail preview
                Group {
                    if let thumb = viewModel.keyFrameThumb {
                        Image(uiImage: thumb)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Rectangle()
                            .fill(Color.gray.opacity(0.2))
                            .overlay {
                                Image(systemName: "photo")
                                    .foregroundStyle(.tertiary)
                            }
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 6) {
                    Slider(value: $viewModel.keyFramePosition, in: 0...1)
                        .onChange(of: viewModel.keyFramePosition) {
                            viewModel.requestKeyFrameUpdate()
                        }

                    Text(String(format: String(localized: "keyframe.time"), viewModel.keyFrameTime))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal)
    }

    // MARK: - Success Screen

    private var successContent: some View {
        VStack(spacing: 24) {
            Spacer()

            // Live Photo preview
            if let imageURL = viewModel.resultImageURL,
               let videoURL = viewModel.resultVideoURL {
                LivePhotoPreview(imageURL: imageURL, videoURL: videoURL)
                    .frame(width: 240, height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(radius: 8)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 80))
                    .foregroundStyle(.green)
                    .symbolEffect(.bounce, value: viewModel.showSuccess)
            }

            Text(String(localized: "success.title"))
                .font(.title2.bold())

            Text(String(localized: "success.subtitle"))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                viewModel.reset()
            } label: {
                Text(String(localized: "success.done"))
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal)
            .padding(.bottom, 32)
        }
    }

    // MARK: - Quality Picker (reusable)

    private var qualityPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "quality.title"))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Picker(String(localized: "quality.title"), selection: $viewModel.qualityLevel) {
                ForEach(QualityLevel.allCases) { level in
                    Text(level.displayName).tag(level)
                }
            }
            .pickerStyle(.segmented)

            Text(viewModel.qualityLevel.localizedSubtitle)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal)
    }

    // MARK: - Converting Overlay (with progress)

    private var convertingOverlay: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.2), lineWidth: 6)
                        .frame(width: 70, height: 70)

                    Circle()
                        .trim(from: 0, to: viewModel.convertProgress)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .frame(width: 70, height: 70)
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.3), value: viewModel.convertProgress)

                    Text("\(Int(viewModel.convertProgress * 100))%")
                        .font(.system(size: 16, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                }

                Text(String(localized: "convert.converting"))
                    .font(.headline)
                Text(String(localized: "convert.wait"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(40)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        }
    }
}

#Preview {
    ContentView()
}
