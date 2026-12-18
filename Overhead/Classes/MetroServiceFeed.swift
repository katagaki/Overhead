import Backbone
import Foundation

extension JourneySession {
    /// Fetch only while an active LCD is visible. PiP and image
    /// exports use the same snapshot and recheck expiry when rendering.
    func watchService(_ network: MetroServiceReport.Network) async {
        guard let url = Self.serviceURL(for: network) else { return }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        while !Task.isCancelled {
            do {
                let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
                let (data, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                    let records = try MetroServiceReport.decode(data, network: network)
                    try Task.checkCancellation()
                    switch network {
                    case .tokyoMetro: metroReports = records
                    case .rinkai: rinkaiReports = records
                    @unknown default: return
                    }
                }
            } catch {
                // Leave the last response in place only through dct:valid.
            }
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
        }
    }

    func watchOperatorStatus(lineID: String, network: MetroServiceReport.Network?) async {
        if let network, Self.serviceURL(for: network) != nil {
            await watchService(network)
            return
        }
        if network == .rinkai { rinkaiReports = [] }
        if network == .tokyoMetro { metroReports = [] }
        let sources = lineID.split(separator: "+").compactMap { id -> (CatalogLine, CatalogOperator, OperatorServiceRule, String)? in
            guard let line = Catalog.line(id: String(id)),
                  let company = Catalog.operatorInfo(id: line.operatorId),
                  let rule = company.serviceRule(for: line.id),
                  let page = StaticTrainData.delayCheckInfo(forLineId: line.id)?.statusPageURL,
                  rule.source(statusPage: page, lineID: line.id) != nil else { return nil }
            let reporter = rule.reportingOperator.flatMap { Catalog.operatorInfo(id: $0) } ?? company
            return (line, reporter, rule, page)
        }
        guard !sources.isEmpty else { return }
        while !Task.isCancelled {
            var reports: [MetroServiceReport] = []
            for (line, company, rule, page) in sources {
                if Task.isCancelled { return }
                if let report = await OperatorServiceClient.shared.report(for: line, rule: rule, page: page,
                                                                          operatorName: company.name) {
                    reports.append(report)
                }
            }
            guard !Task.isCancelled else { return }
            operatorReports = reports
            if network == .rinkai {
                rinkaiReports = reports.filter { $0.lineID.hasPrefix("Railway:JR-East.") || $0.lineID == "Railway:TWR.Rinkai" }
            } else if network == .tokyoMetro {
                metroReports = reports.filter { $0.lineID.hasPrefix("Railway:TokyoMetro.") }
            }
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
        }
    }

    private static func serviceURL(for network: MetroServiceReport.Network) -> URL? {
        #if DEBUG
        if network == .tokyoMetro, let key = ProcessInfo.processInfo.environment["ODPT_CONSUMER_KEY"], !key.isEmpty {
            var url = URLComponents(string: "https://api.odpt.org/api/v4/odpt:TrainInformation")
            url?.queryItems = [
                URLQueryItem(name: "odpt:operator", value: "odpt.Operator:TokyoMetro"),
                URLQueryItem(name: "acl:consumerKey", value: key)
            ]
            return url?.url
        }
        #endif
        // Keep operator credentials out of the distributed app.
        let key = network == .rinkai ? "RinkaiServiceFeedURL" : "MetroServiceFeedURL"
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              let url = URL(string: value), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
}
