//
//  TextRecognizer.swift
//  Aidoku (iOS)
//
//  Created by GameFuzzy on 7/11/26.
//

import UIKit
import Vision

@available(iOS 18.0, *)
class TextRecognizer {
    enum ReadingOrientation {
        case vertical
        case leftToRight
        case rightToLeft
    }

    enum ObservationDirection {
        case topToBottom
        case leftToRight
        case rightToLeft
        case unknown
    }

    struct OCRCharacter {
        let text: String
        let boundingRect: CGRect
    }

    struct OCRObservation {
        let text: String
        let boundingRect: CGRect
        let direction: ObservationDirection
        let confidence: Float
        let characters: [OCRCharacter]
    }

    struct Result {
        let text: String
        let fullText: String
        var charRect: CGRect
        var charRects: [CGRect]
        /// `text` widened backwards by a few characters, for lookups that must match a word the tap
        /// landed inside. hoshidicts only matches prefixes of the string it is given, so a slice that
        /// begins at the tapped character cannot find 经济 when the tap was on 济.
        var lookupWindow: String = ""
        /// Where the tapped character sits inside `lookupWindow`. A result whose match is not longer
        /// than this starts before the tap and does not contain it.
        var windowAnchor: Int = 0
        /// One rect per character of `lookupWindow`, prefix included, so a highlight can be drawn
        /// over a word that begins before the tapped character.
        var windowRects: [CGRect] = []
    }

    struct ParagraphOverlay {
        struct CharHit {
            let text: String
            let rect: CGRect
        }

        struct Segment {
            let text: String
            let rect: CGRect
            let charHits: [CharHit]
        }

        let text: String
        let rect: CGRect
        let segments: [Segment]
    }

    var observations: [OCRObservation] = []
    var cachedClusters: [[Int]] = []
    var cachedOrderedClusters: [[Int]] = []
    var clusterIndexByObservation: [Int: Int] = [:]

    func reset() {
        observations = []
        cachedClusters = []
        cachedOrderedClusters = []
        clusterIndexByObservation = [:]
    }
}

private extension CGRect {
    var center: CGPoint {
        CGPoint(x: midX, y: midY)
    }
}
