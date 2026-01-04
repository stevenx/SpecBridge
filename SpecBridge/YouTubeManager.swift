import Foundation
import SwiftUI
import Combine
import AVFoundation
import HaishinKit
import RTMPHaishinKit
import VideoToolbox

@MainActor
class YouTubeManager: ObservableObject {
    // The connection to the YouTube Server
    private var rtmpConnection = RTMPConnection()
    // The stream object that sends the data (Actor in v2.x)
    private var rtmpStream: RTMPStream!

    @Published var isBroadcasting = false
    @Published var connectionStatus = "Not Connected"
    @Published var streamQuality = "Unknown"
    @Published var bitrate: Double = 0

    // Connection monitoring
    private var connectionTimer: Timer?

    init() {
        rtmpStream = RTMPStream(connection: rtmpConnection)
        print("📺 DEBUG: YouTube manager initialized")
    }

    deinit {
        connectionTimer?.invalidate()
    }

    func startBroadcast(streamKey: String) async {
        // YouTube RTMP servers - try both if needed
        let servers = [
            "rtmp://a.rtmp.youtube.com/live2",
            "rtmp://b.rtmp.youtube.com/live2"
        ]

        print("📺 DEBUG: Starting YouTube broadcast...")
        print("📺 DEBUG: Stream Key: \(streamKey.prefix(8))...")

        connectionStatus = "Connecting to YouTube..."

        // Try each server
        for (index, youtubeURL) in servers.enumerated() {
            do {
                print("📺 DEBUG: Trying server \(index + 1): \(youtubeURL)")

                // Connect and publish
                try await rtmpConnection.connect(youtubeURL)
                print("📺 DEBUG: Connected to \(youtubeURL)")

                try await rtmpStream.publish(streamKey)
                connectionStatus = "Live on YouTube!"
                isBroadcasting = true

                // Start monitoring stream quality
                startQualityMonitoring()

                print("📺 DEBUG: Stream published successfully!")
                return // Success - exit function

            } catch {
                print("❌ DEBUG: Server \(index + 1) failed: \(error)")
                connectionStatus = "Trying backup server..."

                // If this was the last server, set final error
                if index == servers.count - 1 {
                    connectionStatus = "Connection Failed: \(error.localizedDescription)"
                    isBroadcasting = false
                    print("❌ DEBUG: All servers failed. Error: \(error)")
                } else {
                    // Wait a bit before trying next server
                    try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
                }
            }
        }
    }

    func stopBroadcast() async {
        print("📺 DEBUG: Stopping YouTube broadcast...")

        stopQualityMonitoring()

        do {
            try await rtmpConnection.close()
            print("📺 DEBUG: Connection closed successfully")
        } catch {
            print("❌ DEBUG: Error closing stream: \(error)")
        }

        isBroadcasting = false
        connectionStatus = "Not Connected"
        streamQuality = "Unknown"
        bitrate = 0

        print("📺 YouTube streaming stopped")
    }

    private func startQualityMonitoring() {
        connectionTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.updateStreamQuality()
            }
        }
    }

    private func stopQualityMonitoring() {
        connectionTimer?.invalidate()
        connectionTimer = nil
    }

    private func updateStreamQuality() async {
        // Monitor stream statistics
        let currentInfo = await rtmpStream.info

        // Calculate estimated bitrate based on bytes per second
        let bytesPerSecond = currentInfo.currentBytesPerSecond
        bitrate = Double(bytesPerSecond * 8) // Convert bytes to bits

        // Determine quality based on bitrate
        switch bitrate {
        case 0..<500_000:
            streamQuality = "Low"
        case 500_000..<1_500_000:
            streamQuality = "Medium"
        case 1_500_000..<3_000_000:
            streamQuality = "High"
        default:
            streamQuality = "Ultra"
        }

        // Log connection health occasionally
        if arc4random_uniform(15) == 0 { // Every ~30 seconds
            print("📺 DEBUG: Stream health - Bitrate: \(Int(bitrate/1000))kbps, Quality: \(streamQuality)")
        }
    }

    // MARK: - Frame Processing

    func processVideoFrame(_ buffer: CMSampleBuffer) {
        guard isBroadcasting else { return }

        // Send frame to stream
        // HaishinKit will automatically scale/crop to 1080x1440 based on videoSettings
        Task {
            try? await rtmpStream.append(buffer)

            // Log occasionally
            if arc4random_uniform(300) == 0 {
                print("📺 DEBUG: Video frames flowing to YouTube...")
            }
        }
    }

    // MARK: - Stream Health Monitoring

    func getStreamStats() -> (bitrate: Double, quality: String, isHealthy: Bool) {
        let isHealthy = isBroadcasting &&
                       !connectionStatus.contains("Error") &&
                       !connectionStatus.contains("Failed") &&
                       bitrate > 500_000 // Minimum acceptable bitrate

        return (bitrate: bitrate, quality: streamQuality, isHealthy: isHealthy)
    }
}
