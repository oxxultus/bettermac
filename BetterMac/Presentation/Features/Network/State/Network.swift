import SwiftUI

struct TrafficSample {
    let time: Date
    let received: Double
    let sent: Double
}

struct SpeedTestSample: Identifiable, Codable {
    let id: UUID
    let date: Date
    let downloadMbps: Double
    let uploadMbps: Double
    let latencyMs: Double
}

extension AppModel {
    var liveDownloadMbps: Double? { trafficHistory.last?.received }
    var liveUploadMbps: Double? { trafficHistory.last?.sent }

    func setNetworkFeatureEnabled(_ enabled: Bool) {
        recordFeature(.network, enabled: enabled)
        if enabled {
            requestNetworkRefresh()
        } else {
            networkRefreshTask?.cancel()
            networkRefreshTask = nil
            previousNetworkCounters = nil
            trafficHistory = []
            cancelSpeedTest()
        }
    }

    func requestNetworkRefresh() {
        guard isFeatureEnabled(.network), networkRefreshTask == nil else { return }
        networkRefreshTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let snapshot = await Task.detached(priority: .utility) { MacNetwork.network() }.value
            // An old sample can arrive after a rapid OFF → ON. Leave the new task intact.
            guard !Task.isCancelled, let self else { return }
            self.networkRefreshTask = nil
            self.receiveNetwork(snapshot)
        }
    }

    private func receiveNetwork(_ network: NetworkSnapshot) {
        if wifiEnabled != network.isPowered { wifiEnabled = network.isPowered }
        if networkName != network.name { networkName = network.name }
        if ipAddress != network.ipAddress { ipAddress = network.ipAddress }
        if wifiRate != network.wifiRate { wifiRate = network.wifiRate }
        if wifiRSSI != network.wifiRSSI { wifiRSSI = network.wifiRSSI }
        if ethernetName != network.ethernetName { ethernetName = network.ethernetName }
        if ethernetConnected != network.ethernetConnected { ethernetConnected = network.ethernetConnected }
        if ethernetSpeed != network.ethernetSpeed { ethernetSpeed = network.ethernetSpeed }
        let now = Date()
        // Never label a counter reset or a long gap between polls as current traffic.
        defer { previousNetworkCounters = (network.receivedBytes, network.sentBytes, now) }
        guard let previous = previousNetworkCounters else { return }
        let seconds = now.timeIntervalSince(previous.date)
        let down = bmc_mbps(network.receivedBytes, previous.received, seconds)
        let up = bmc_mbps(network.sentBytes, previous.sent, seconds)
        guard down.isFinite, up.isFinite else {
            if !trafficHistory.isEmpty { trafficHistory = [] }
            return
        }
        trafficHistory = Array(trafficHistory.suffix(35)) + [TrafficSample(time: now, received: down, sent: up)]

    }

    func setWiFiEnabled(_ value: Bool) {
        guard isFeatureEnabled(.network) else { return }
        wifiEnabled = value
        perform { try MacNetwork.setWiFiPower(value) }
    }
}
