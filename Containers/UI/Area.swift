import SwiftUI

nonisolated enum Area: String, CaseIterable, Identifiable, Hashable {
    case containers
    case stacks
    case images
    case networks
    case volumes
    case machines
    case kubernetes
    case builder
    case registries
    case system

    var id: String { rawValue }

    var titleKey: LocalizedStringKey { LocalizedStringKey(title) }

    var title: String {
        switch self {
        case .containers: String(localized: "Containers")
        case .stacks: String(localized: "Stacks")
        case .images: String(localized: "Images")
        case .networks: String(localized: "Networks")
        case .volumes: String(localized: "Volumes")
        case .machines: String(localized: "Machines")
        case .kubernetes: String(localized: "Kubernetes")
        case .builder: String(localized: "Builder")
        case .registries: String(localized: "Registries")
        case .system: String(localized: "System")
        }
    }

    var systemImage: String {
        switch self {
        case .containers: "shippingbox"
        case .stacks: "rectangle.3.group"
        case .images: "square.stack.3d.up"
        case .networks: "network"
        case .volumes: "externaldrive"
        case .machines: "server.rack"
        case .kubernetes: "circle.hexagongrid"
        case .builder: "hammer"
        case .registries: "person.badge.key"
        case .system: "gearshape"
        }
    }

    static let resources: [Area] = [.containers, .stacks, .images, .networks, .volumes, .machines, .kubernetes]
    static let tools: [Area] = [.builder, .registries, .system]
}
