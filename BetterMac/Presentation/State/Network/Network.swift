import SwiftUI

extension AppModel {
    func requestNetworkRefresh() {
        guard !networkRefreshInFlight else { return }
        networkRefreshInFlight = true
        Task { [weak self] in
            let snapshot = await Task.detached(priority: .utility) { MacNetwork.network() }.value
            self?.receiveNetwork(snapshot)
        }
    }

    private func receiveNetwork(_ network: NetworkSnapshot) {
        networkRefreshInFlight = false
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
        wifiEnabled = value
        perform { try MacNetwork.setWiFiPower(value) }
    }
}
