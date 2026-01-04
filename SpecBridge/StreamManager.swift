import Foundation
import SwiftUI
import Combine
import UIKit
import AVFoundation
import MWDATCore
import MWDATCamera

@MainActor
class StreamManager: ObservableObject {
    @Published var currentFrame: UIImage?
    @Published var status = "Ready to Stream"
    @Published var isStreaming = false
    
    private var streamSession: StreamSession?
    private var token: AnyListenerToken?

    // Reference to streaming managers (set from ContentView)
    var youtubeManager: YouTubeManager?
    var twitchManager: TwitchManager?
    
    private func configureAudio() {
        let session = AVAudioSession.sharedInstance()
        do {
            // Sets iOS to allow Bluetooth audio (prevents "Video Paused" error)
            try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker])
            try session.setActive(true)
            print("Audio session configured successfully")
        } catch {
            print("Failed to configure audio session: \(error)")
        }
    }
    
    func startStreaming() async {
        status = "Checking permissions..."
        
        // Debug: Prüfen Sie die Verbindung zur Brille
        let wearables = Wearables.shared
        print("🔍 Debug: Wearables available: \(wearables)")
        
        let currentStatus = try? await Wearables.shared.checkPermissionStatus(.camera)
        print("🔍 Debug: Camera permission status: \(String(describing: currentStatus))")
        
        if currentStatus != .granted {
            status = "Requesting permission..."
            print("🔍 Debug: Requesting camera permission...")
            
            let requestResult = try? await Wearables.shared.requestPermission(.camera)
            print("🔍 Debug: Permission request result: \(String(describing: requestResult))")
            
            if requestResult != .granted {
                status = "Permission denied. Check Meta AI app."
                print("❌ Debug: Permission denied - check Meta AI app connection")
                return
            }
        }
        
        status = "Configuring Audio..."
        configureAudio()
        
        status = "Configuring session..."
        let selector = AutoDeviceSelector(wearables: Wearables.shared)
        print("🔍 Debug: Device selector created: \(selector)")
        
        // High quality configuration - test performance!
        let config = StreamSessionConfig(
            videoCodec: .raw,
            resolution: .high, // Maximum quality
            frameRate: 30 // Smooth playback
        )
        
        let session = StreamSession(streamSessionConfig: config, deviceSelector: selector)
        print("🔍 Debug: Stream session created successfully")
        self.streamSession = session
        
        // --- VIDEO HANDLING ---
        token = session.videoFramePublisher.listen { [weak self] frame in
            // 1. Create the visual image for the iPhone screen
            if let image = frame.makeUIImage() {
                Task { @MainActor in
                    self?.currentFrame = image
                    self?.status = "Streaming Live"
                    self?.isStreaming = true
                }
            } else {
                print("⚠️ DEBUG: Could not create UIImage from frame")
            }

            // 2. Extract the RAW buffer for streaming platform
            let buffer = frame.sampleBuffer

            // Send to both managers (each handles its own state)
            Task { @MainActor in
                self?.youtubeManager?.processVideoFrame(buffer)
                self?.twitchManager?.processVideoFrame(buffer)
            }
        }

        status = "Starting stream..."
        await session.start()
        print("📺 DEBUG: Stream session started, waiting for frames...")
    }
    
    func stopStreaming() async {
        status = "Stopping..."
        await streamSession?.stop()

        // Ensure streaming platforms stop when glasses stop
        await youtubeManager?.stopBroadcast()
        await twitchManager?.stopBroadcast()

        status = "Ready to Stream"
        isStreaming = false
        currentFrame = nil
    }
}
