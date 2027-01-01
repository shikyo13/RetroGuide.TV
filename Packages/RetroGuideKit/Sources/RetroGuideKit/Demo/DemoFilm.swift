import Foundation

/// The films the demo plays: open movies by the Blender Foundation, licensed
/// for reuse with credit (Creative Commons Attribution).
public enum DemoFilm: String, Sendable, CaseIterable, Identifiable {
    case elephantsDream = "elephants-dream"
    case bigBuckBunny = "big-buck-bunny"
    case sintel
    case tearsOfSteel = "tears-of-steel"
    case glassHalf = "glass-half"
    case spring
    case coffeeRun = "coffee-run"

    public var id: String { rawValue }

    /// The film's own title, the same in every language.
    public var title: String {
        switch self {
        case .elephantsDream: "Elephants Dream"
        case .bigBuckBunny: "Big Buck Bunny"
        case .sintel: "Sintel"
        case .tearsOfSteel: "Tears of Steel"
        case .glassHalf: "Glass Half"
        case .spring: "Spring"
        case .coffeeRun: "Coffee Run"
        }
    }

    /// As named in each film's closing credits, which give no version for Elephants Dream.
    public var license: String {
        switch self {
        case .elephantsDream: "CC BY"
        case .bigBuckBunny, .sintel, .tearsOfSteel: "CC BY 3.0"
        case .glassHalf, .spring, .coffeeRun: "CC BY 4.0"
        }
    }

    public var copyright: String {
        switch self {
        case .elephantsDream: "Blender Foundation, Netherlands Media Art Institute"
        case .bigBuckBunny: "Blender Foundation, Janus Bager Kristensen"
        case .sintel, .tearsOfSteel, .glassHalf, .spring, .coffeeRun: "Blender Foundation"
        }
    }

    /// Where the film comes from, for its credit.
    public var source: String {
        switch self {
        case .elephantsDream: "orange.blender.org"
        case .bigBuckBunny: "peach.blender.org"
        case .sintel: "durian.blender.org"
        case .tearsOfSteel: "mango.blender.org"
        case .glassHalf, .spring, .coffeeRun: "studio.blender.org"
        }
    }

    var year: Int {
        switch self {
        case .elephantsDream: 2006
        case .bigBuckBunny: 2008
        case .sintel: 2010
        case .tearsOfSteel: 2012
        case .glassHalf: 2015
        case .spring: 2019
        case .coffeeRun: 2020
        }
    }

    /// Length of the hosted file in whole seconds.
    var duration: TimeInterval {
        switch self {
        case .elephantsDream: 653
        case .bigBuckBunny: 634
        case .sintel: 888
        case .tearsOfSteel: 734
        case .glassHalf: 193
        case .spring: 464
        case .coffeeRun: 184
        }
    }

    var audience: Audience {
        switch self {
        case .bigBuckBunny: .kids
        case .glassHalf, .spring, .coffeeRun: .family
        case .elephantsDream, .sintel, .tearsOfSteel: .teen
        }
    }

    var summary: String {
        switch self {
        case .elephantsDream: String(localized: "Two men explore a strange machine that never ends.", bundle: .module)
        case .bigBuckBunny: String(localized: "A giant rabbit takes revenge on three rodents who bully him.", bundle: .module)
        case .sintel: String(localized: "A young woman searches the world for her lost dragon.", bundle: .module)
        case .tearsOfSteel: String(localized: "Fighters and scientists gather in Amsterdam to save the world from robots.", bundle: .module)
        case .glassHalf: String(localized: "Two art critics argue about every picture in a gallery.", bundle: .module)
        case .spring: String(localized: "A shepherd girl and her dog meet ancient spirits to bring back spring.", bundle: .module)
        case .coffeeRun: String(localized: "A young woman runs through the memories of a past relationship.", bundle: .module)
        }
    }
}
