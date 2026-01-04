import SwiftUI
import MWDATCore

struct ContentView: View {
    // Storage for stream keys
    @AppStorage("youtube_key") private var youtubeStreamKey: String = ""
    @AppStorage("twitch_key") private var twitchStreamKey: String = ""
    @AppStorage("platform") private var selectedPlatform: String = "youtube"

    // Our managers
    @StateObject private var streamManager = StreamManager()
    @StateObject private var youtubeManager = YouTubeManager()
    @StateObject private var twitchManager = TwitchManager()

    var body: some View {
        Group {
            if youtubeStreamKey.isEmpty && twitchStreamKey.isEmpty {
                // 1. SETUP SCREEN
                SetupView(youtubeKey: $youtubeStreamKey, twitchKey: $twitchStreamKey, platform: $selectedPlatform)
            } else {
                // 2. STREAMING SCREEN
                StreamingView(
                    streamManager: streamManager,
                    youtubeManager: youtubeManager,
                    twitchManager: twitchManager,
                    platform: $selectedPlatform,
                    youtubeKey: youtubeStreamKey,
                    twitchKey: twitchStreamKey,
                    onLogout: {
                        youtubeStreamKey = ""
                        twitchStreamKey = ""
                    }
                )
            }
        }
        .onAppear {
            // Link managers to stream manager
            streamManager.youtubeManager = youtubeManager
            streamManager.twitchManager = twitchManager
        }
        .onOpenURL { url in
            Task { try? await Wearables.shared.handleUrl(url) }
        }
    }
}

// --- SUB-VIEW: SETUP ---
struct SetupView: View {
    @Binding var youtubeKey: String
    @Binding var twitchKey: String
    @Binding var platform: String
    @State private var inputKey = ""

    var body: some View {
        VStack(spacing: 20) {
            Text("Live Streaming Setup")
                .font(.largeTitle).bold()

            Picker("Platform", selection: $platform) {
                Text("YouTube").tag("youtube")
                Text("Twitch").tag("twitch")
            }
            .pickerStyle(.segmented)
            .padding()

            Text("Enter your \(platform == "youtube" ? "YouTube" : "Twitch") Stream Key")
                .font(.headline)

            if platform == "youtube" {
                Text("Get it from: YouTube Studio → Go Live → Stream")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Text("Get it from: Twitch Dashboard → Settings → Stream")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            TextField("Stream Key", text: $inputKey)
                .textFieldStyle(.roundedBorder)
                .padding()
                .onAppear {
                    inputKey = platform == "youtube" ? youtubeKey : twitchKey
                }
                .onChange(of: platform) { _, _ in
                    inputKey = platform == "youtube" ? youtubeKey : twitchKey
                }

            Button("Connect to Meta Glasses") {
                try? Wearables.shared.startRegistration()
            }
            .buttonStyle(.bordered)

            Button("Save & Continue") {
                if !inputKey.isEmpty {
                    if platform == "youtube" {
                        youtubeKey = inputKey
                    } else {
                        twitchKey = inputKey
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(inputKey.isEmpty)
        }
        .padding()
    }
}

// --- SUB-VIEW: STREAMING ---
struct StreamingView: View {
    @ObservedObject var streamManager: StreamManager
    @ObservedObject var youtubeManager: YouTubeManager
    @ObservedObject var twitchManager: TwitchManager

    @Binding var platform: String
    var youtubeKey: String
    var twitchKey: String
    var onLogout: () -> Void

    private var currentManager: any ObservableObject {
        platform == "youtube" ? youtubeManager : twitchManager
    }

    private var currentKey: String {
        platform == "youtube" ? youtubeKey : twitchKey
    }

    var body: some View {
        VStack(spacing: 20) {
            // Platform selector
            Picker("Platform", selection: $platform) {
                Text("YouTube").tag("youtube")
                Text("Twitch").tag("twitch")
            }
            .pickerStyle(.segmented)
            .padding()

            // Platform indicator
            HStack {
                Image(systemName: platform == "youtube" ? "play.rectangle" : "video")
                    .foregroundColor(platform == "youtube" ? .red : .purple)
                Text("Streaming to \(platform == "youtube" ? "YouTube" : "Twitch")")
                    .font(.headline)
                    .foregroundColor(platform == "youtube" ? .red : .purple)
                Spacer()
            }
            .padding()
            .background((platform == "youtube" ? Color.red : Color.purple).opacity(0.1))
            .cornerRadius(8)

            // Video Preview
            ZStack {
                Color.black
                if let videoImage = streamManager.currentFrame {
                    Image(uiImage: videoImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .clipped()
                } else {
                    Text("Glasses Offline").foregroundStyle(.gray)
                }
            }
            .frame(height: 400)
            .cornerRadius(12)

            // Status Info
            VStack(spacing: 8) {
                Text("Glasses: \(streamManager.status)")

                HStack {
                    if platform == "youtube" {
                        Text("YouTube: \(youtubeManager.connectionStatus)")
                            .bold()
                            .foregroundStyle(youtubeManager.isBroadcasting ? .green : .red)

                        if youtubeManager.isBroadcasting {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(qualityColor)
                                    .frame(width: 8, height: 8)
                                Text(youtubeManager.streamQuality)
                                    .font(.caption)
                                    .foregroundColor(qualityColor)
                            }
                        }
                    } else {
                        Text("Twitch: \(twitchManager.connectionStatus)")
                            .bold()
                            .foregroundStyle(twitchManager.isBroadcasting ? .green : .red)
                    }
                }

                if platform == "youtube" && youtubeManager.isBroadcasting && youtubeManager.bitrate > 0 {
                    Text("📊 \(Int(youtubeManager.bitrate / 1000)) kbps")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            HStack(spacing: 15) {
                Button(streamManager.isStreaming ? "Stop All" : "Go Live") {
                    Task {
                        if streamManager.isStreaming {
                            await streamManager.stopStreaming()
                        } else {
                            await streamManager.startStreaming()
                            if platform == "youtube" {
                                await youtubeManager.startBroadcast(streamKey: youtubeKey)
                            } else {
                                await twitchManager.startBroadcast(streamKey: twitchKey)
                            }
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(streamManager.isStreaming ? .red : (platform == "youtube" ? .red : .purple))

                Button("Logout") {
                    onLogout()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
    }
    
    private var qualityColor: Color {
        switch youtubeManager.streamQuality {
        case "Low": return .red
        case "Medium": return .orange
        case "High": return .green
        case "Ultra": return .blue
        default: return .gray
        }
    }
}

#Preview {
    ContentView()
}
