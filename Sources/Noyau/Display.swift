/// Comment le code est dessiné sur un écran.
public enum IslandStyle: String, Codable, Sendable, CaseIterable {
    /// Noir : autour de l'encoche, ou en gouttes.
    case dark
    /// Le Liquid Glass de macOS.
    case glass
}

public struct ConnectedScreen: Equatable, Sendable {
    /// L'identifiant de l'écran, le même quand on le rebranche.
    public let id: String
    public let hasNotch: Bool
    public let isMain: Bool

    public init(id: String, hasNotch: Bool, isMain: Bool) {
        self.id = id
        self.hasNotch = hasNotch
        self.isMain = isMain
    }
}

/// Les écrans qui reçoivent les codes, et leur style.
public struct DisplayPreferences: Equatable, Sendable {
    public struct Choice: Codable, Equatable, Sendable {
        /// `nil` : jamais réglé.
        public var isOn: Bool?
        public var style: IslandStyle?

        public init(isOn: Bool? = nil, style: IslandStyle? = nil) {
            self.isOn = isOn
            self.style = style
        }
    }

    /// Le code arrive sur l'écran du pointeur, au lieu des écrans choisis.
    public var followsPointer: Bool
    /// Les écrans débranchés restent ici : leur réglage revient avec eux.
    public var choices: [String: Choice]

    public init(followsPointer: Bool = false, choices: [String: Choice] = [:]) {
        self.followsPointer = followsPointer
        self.choices = choices
    }

    /// Un écran jamais vu reçoit les codes : mieux vaut un code de trop qu'un code manqué.
    public func isOn(_ screen: ConnectedScreen) -> Bool { choices[screen.id]?.isOn ?? true }

    /// Autour d'une encoche, toujours en noir, même si le verre y avait été choisi : le verre est réservé aux gouttes.
    public func style(_ screen: ConnectedScreen) -> IslandStyle { screen.hasNotch ? .dark : choices[screen.id]?.style ?? .glass }

    /// Où montrer un code qui arrive. Jamais vide s'il y a un écran : sinon, le code serait perdu.
    public func targets(among screens: [ConnectedScreen], pointer: String?) -> [String] {
        if followsPointer, let screen = screens.first(where: { $0.id == pointer }) { return [screen.id] }
        let chosen = followsPointer ? [] : screens.filter(isOn)
        if !chosen.isEmpty { return chosen.map(\.id) }
        return (screens.first(where: \.isMain) ?? screens.first).map { [$0.id] } ?? []
    }
}
