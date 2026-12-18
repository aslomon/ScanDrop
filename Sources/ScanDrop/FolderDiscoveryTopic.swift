import Darwin
import Foundation

enum DiscoveryTopic: Int, CaseIterable, Sendable {
    case invoices, taxes, insurance, contracts, finances, home, health, official, documents

    static func match(_ name: String) -> Self? {
        let words = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split(whereSeparator: { !$0.isLetter })
        return allCases.first { topic in
            topic.keywords.contains { keyword in words.contains { keyword == "tax" ? $0 == keyword : $0.hasPrefix(keyword) } }
        }
    }

    private var keywords: [String] {
        switch self {
        case .invoices: ["rechnung", "beleg", "facture", "invoice", "receipt", "quittance", "发票", "账单", "收据"]
        case .taxes: ["steuer", "tax", "taxes", "taxation", "impot", "fiscal", "税"]
        case .insurance: ["versicherung", "policen", "assurance", "insurance", "保单", "保险"]
        case .contracts: ["vertrag", "vertrage", "contract", "contrat", "vereinbarung", "合同", "协议"]
        case .finances: ["konto", "bank", "financ", "releve", "gehalt", "paie", "payroll", "银行", "财务"]
        case .home: ["wohnung", "immobil", "nebenkosten", "miete", "vermiet", "logement", "property", "rental", "房屋", "租赁"]
        case .health: ["gesundheit", "arzt", "zahnarzt", "befund", "health", "medical", "medecin", "sante", "健康", "医疗"]
        case .official: ["behorden", "bescheid", "urkunde", "zeugnis", "certificate", "attestation", "certificat", "证件", "证明"]
        case .documents: ["dokument", "document", "unterlagen", "papier", "ablage", "archiv", "文档", "文件", "档案"]
        }
    }
}

struct DiscoveryDirectoryIdentity: Hashable, Sendable {
    let device: dev_t
    let inode: ino_t
    let birthSeconds: Int
    let birthNanoseconds: Int

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
        birthSeconds = info.st_birthtimespec.tv_sec
        birthNanoseconds = info.st_birthtimespec.tv_nsec
    }
}

struct DiscoveredFolder: Identifiable, Sendable {
    let location: URL
    let directoryIdentity: DiscoveryDirectoryIdentity
    let pdfCount: Int
    let topic: DiscoveryTopic?
    let evidence: Evidence
    var id: URL { location }

    enum Evidence: Sendable { case matchingNames, folderName, fileNames, pdfs }

    var score: Int {
        let signal =
            switch evidence {
            case .matchingNames: 360
            case .folderName: pdfCount > 0 ? 270 : 140
            case .fileNames: 230
            case .pdfs: 50
            }
        let specificity = topic == nil || topic == .documents ? 0 : 65
        return signal + specificity + min(pdfCount, 30)
    }
}

struct FolderDiscoveryResult: Sendable {
    let folders: [DiscoveredFolder]
    let inaccessible: Bool
    let limited: Bool
}

struct FolderEvidence {
    private var count = 0
    private var topics: [DiscoveryTopic: Int] = [:]

    mutating func record(_ name: String) {
        count += 1
        let stem = (name as NSString).deletingPathExtension
        if let topic = DiscoveryTopic.match(stem) { topics[topic, default: 0] += 1 }
    }

    func suggestion(_ directory: URL, identity: DiscoveryDirectoryIdentity) -> DiscoveredFolder? {
        let nameTopic = DiscoveryTopic.match(directory.lastPathComponent)
        let fileTopic = topics.keys.max { left, right in
            let a = topics[left, default: 0]
            let b = topics[right, default: 0]
            return a == b ? left.rawValue > right.rawValue : a < b
        }
        let corroborated = nameTopic != nil && nameTopic == fileTopic
        let fileEvidence = fileTopic.map { topics[$0, default: 0] } ?? 0
        let signal: DiscoveredFolder.Evidence
        if corroborated {
            signal = .matchingNames
        } else if let nameTopic, nameTopic != .documents || (fileEvidence == 0 && count > 0) {
            signal = .folderName
        } else if fileEvidence > 0 {
            signal = .fileNames
        } else if count >= 2 {
            signal = .pdfs
        } else {
            return nil
        }
        let topic = signal == .fileNames ? fileTopic : nameTopic
        return DiscoveredFolder(
            location: directory, directoryIdentity: identity, pdfCount: count, topic: topic, evidence: signal)
    }
}
