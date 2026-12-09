//
//  TextRecognizer+Lookup.swift
//  Aidoku (iOS)
//
//  Created by GameFuzzy on 7/11/26.
//

import UIKit

@available(iOS 18.0, *)
extension TextRecognizer {
    func findText(at viewPoint: CGPoint, in imageView: UIView, imageSize: CGSize) -> Result? {
        let sourceObservations: [(offset: Int, element: OCRObservation)] = Array(observations.enumerated())
        guard
            !sourceObservations.isEmpty,
            let normalizedPoint = normalizedImagePoint(viewPoint, in: imageView, imageSize: imageSize)
        else {
            return nil
        }

        let hitCandidates = sourceObservations.filter { $0.element.boundingRect.contains(normalizedPoint) }

        let primary: (offset: Int, element: OCRObservation)? = hitCandidates.min { lhs, rhs in
            let lhsArea = lhs.element.boundingRect.width * lhs.element.boundingRect.height
            let rhsArea = rhs.element.boundingRect.width * rhs.element.boundingRect.height
            if lhsArea != rhsArea {
                return lhsArea < rhsArea
            }
            if lhs.element.confidence != rhs.element.confidence {
                return lhs.element.confidence > rhs.element.confidence
            }
            return lhs.offset < rhs.offset
        }

        guard
            let (primaryIndex, primaryObservation) = primary,
            case let primaryCharacters = primaryObservation.characters,
            !primaryCharacters.isEmpty,
            let bestOffset = primaryCharacters.firstIndex(where: { $0.boundingRect.contains(normalizedPoint) })
        else {
            return nil
        }

        let anchorRect = viewRect(from: primaryObservation.boundingRect, in: imageView, imageSize: imageSize)
        let orderedCluster = orderedClusterForObservation(primaryIndex) ?? [primaryIndex]

        var lookupSlice = ""
        var charRects: [CGRect] = []
        var includeFromCurrent = false

        for clusterIndex in orderedCluster {
            let clusterObservation = observations[clusterIndex]
            let characters = clusterObservation.characters
            guard !characters.isEmpty else { continue }

            let startOffset: Int
            if clusterIndex == primaryIndex {
                includeFromCurrent = true
                startOffset = bestOffset
            } else if includeFromCurrent {
                startOffset = 0
            } else {
                continue
            }

            // the slice is taken from the character list, not from the observation's string: the
            // string is trimmed, so an offset counted in characters can land on the wrong place in it
            // and, at the end of the string, past it
            guard startOffset < characters.count else { continue }

            lookupSlice += characters[startOffset...].map { $0.text }.joined()

            for character in characters[startOffset...] {
                charRects.append(viewRect(from: character.boundingRect, in: imageView, imageSize: imageSize))
            }
        }

        let contextText = orderedCluster
            .map { observations[$0].text }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // A word the tap landed inside cannot be found by a lookup that starts at the tapped
        // character: hoshidicts resolves the longest prefix of what it is handed and nothing before
        // it. The window is widened backwards by at most `lookback` characters, first inside the
        // tapped observation and then from the ones before it in the cluster, and the tap's position
        // in it lets the lookup match that word and reject the matches that end before the tap.
        let lookback = 4
        // characters and rects are carried together: the highlight has to cover a word that starts
        // before the tap, so every prefix character needs its own rect
        var prefix: [(text: String, rect: CGRect)] = []
        // first from the tapped observation itself, which is where a tap inside a word lands
        if bestOffset > 0 {
            // the character list is the exact per-character view, so it is used rather than the raw
            // string, which can carry newlines that the list skips
            prefix = primaryCharacters[..<bestOffset].suffix(lookback).map {
                ($0.text, viewRect(from: $0.boundingRect, in: imageView, imageSize: imageSize))
            }
        }
        // then top up from the observations before it in the cluster
        if prefix.count < lookback,
           let primaryPosition = orderedCluster.firstIndex(of: primaryIndex),
           primaryPosition > 0 {
            var preceding: [(text: String, rect: CGRect)] = []
            for index in orderedCluster[..<primaryPosition] {
                preceding += observations[index].characters.map {
                    ($0.text, viewRect(from: $0.boundingRect, in: imageView, imageSize: imageSize))
                }
            }
            prefix = Array((preceding + prefix).suffix(lookback))
        }
        let prefixChars = prefix.map { $0.text }.joined()
        let window = prefixChars + lookupSlice

        return Result(
            text: lookupSlice,
            fullText: contextText.isEmpty ? primaryObservation.text : contextText,
            charRect: anchorRect,
            charRects: charRects,
            lookupWindow: window,
            windowAnchor: prefix.count,
            windowRects: prefix.map { $0.rect } + charRects
        )
    }

    func paragraphOverlays(in imageView: UIView, imageSize: CGSize) -> [ParagraphOverlay] {
        let clusters = cachedClusters
        guard !clusters.isEmpty else { return [] }

        return clusters.compactMap { cluster -> ParagraphOverlay? in
            let indices = orderedClusterIndices(cluster)

            var mergedRect: CGRect = .null
            for index in indices {
                mergedRect = mergedRect.union(observations[index].boundingRect)
            }

            guard !mergedRect.isNull, !mergedRect.isEmpty else { return nil }
            let overlayRect = viewRect(from: mergedRect, in: imageView, imageSize: imageSize)
            guard overlayRect.width > 12, overlayRect.height > 8 else { return nil }

            struct SegmentBuild {
                let text: String
                let rect: CGRect
                let charRects: [CGRect]
            }

            let segmentBuilds = indices.compactMap { index -> SegmentBuild? in
                let observation = observations[index]
                let text = observation.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                let rect = viewRect(from: observation.boundingRect, in: imageView, imageSize: imageSize)
                guard !rect.isNull, !rect.isEmpty else { return nil }
                let charRects = observation.characters.map { viewRect(from: $0.boundingRect, in: imageView, imageSize: imageSize) }
                guard !charRects.isEmpty else { return nil }
                return .init(text: text, rect: rect, charRects: charRects)
            }

            let mergedText = segmentBuilds.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !mergedText.isEmpty else { return nil }

            var currentOffset = 0
            let segments = segmentBuilds.map { segment -> ParagraphOverlay.Segment in
                let startOffset = currentOffset
                currentOffset += segment.text.count

                let charHits = segment.charRects.enumerated().compactMap { idx, rect -> ParagraphOverlay.CharHit? in
                    let globalOffset = startOffset + idx
                    guard globalOffset < mergedText.count else { return nil }
                    let sliceStart = mergedText.index(mergedText.startIndex, offsetBy: globalOffset)
                    let slice = String(mergedText[sliceStart...])
                    guard !slice.isEmpty else { return nil }
                    return .init(text: slice, rect: rect)
                }

                return .init(text: segment.text, rect: segment.rect, charHits: charHits)
            }

            return ParagraphOverlay(
                text: mergedText,
                rect: overlayRect.insetBy(dx: -2, dy: -1),
                segments: segments
            )
        }
    }

    private func normalizedImagePoint(_ viewPoint: CGPoint, in imageView: UIView, imageSize: CGSize) -> CGPoint? {
        let viewSize = imageView.bounds.size
        guard viewSize.width > 0, viewSize.height > 0 else { return nil }

        let widthRatio = viewSize.width / imageSize.width
        let heightRatio = viewSize.height / imageSize.height
        let scale = min(widthRatio, heightRatio)

        let scaledWidth = imageSize.width * scale
        let scaledHeight = imageSize.height * scale
        let offsetX = (viewSize.width - scaledWidth) / 2
        let offsetY = (viewSize.height - scaledHeight) / 2

        let imageRect = CGRect(x: offsetX, y: offsetY, width: scaledWidth, height: scaledHeight)
        guard imageRect.contains(viewPoint) else { return nil }

        let normalizedX = (viewPoint.x - imageRect.origin.x) / imageRect.width
        let normalizedY = 1 - (viewPoint.y - imageRect.origin.y) / imageRect.height

        return CGPoint(x: normalizedX, y: normalizedY)
    }

    private func viewRect(from normalizedRect: CGRect, in imageView: UIView, imageSize: CGSize) -> CGRect {
        let viewSize = imageView.bounds.size

        let widthRatio = viewSize.width / imageSize.width
        let heightRatio = viewSize.height / imageSize.height
        let scale = min(widthRatio, heightRatio)

        let scaledWidth = imageSize.width * scale
        let scaledHeight = imageSize.height * scale
        let offsetX = (viewSize.width - scaledWidth) / 2
        let offsetY = (viewSize.height - scaledHeight) / 2

        let x = offsetX + normalizedRect.origin.x * scaledWidth
        let y = offsetY + (1 - normalizedRect.origin.y - normalizedRect.height) * scaledHeight
        let width = normalizedRect.width * scaledWidth
        let height = normalizedRect.height * scaledHeight

        return CGRect(x: x, y: y, width: width, height: height)
    }
}
