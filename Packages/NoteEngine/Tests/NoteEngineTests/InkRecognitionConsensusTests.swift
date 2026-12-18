import Foundation
import Testing
@testable import NoteEngine

struct InkRecognitionConsensusTests {
    private func line(_ text: String, confidence: Double = 0.8,
                      x: Double = 10, y: Double = 20, width: Double = 100,
                      height: Double = 20) -> PageRecognition.Line {
        .init(text: text, confidence: confidence,
              box: Rect(x: x, y: y, width: width, height: height))
    }

    @Test func twoAlternativeRastersCorrectThePrimaryWithAnIntactObservation() {
        let primary = line("HION", confidence: 1)
        let second = line("NOTE", confidence: 0.9, x: 12, width: 98)
        let third = line("NOTE", confidence: 0.95, x: 11, width: 99)
        #expect(InkRecognitionConsensus.resolve([[primary], [second], [third]]) == [third])
    }

    @Test func confidenceAloneCannotReplaceAnUnconfirmedPrimary() {
        let primary = line("NOTE", confidence: 0.2)
        #expect(InkRecognitionConsensus.resolve([
            [primary], [line("HION", confidence: 1)], [line("ON", confidence: 1)]
        ]) == [primary])
    }

    @Test func blankAlternativeObservationsCannotErasePrimaryText() {
        let primary = line("confirmed word", confidence: 0.6)
        #expect(InkRecognitionConsensus.resolve([
            [primary], [line("", confidence: 1)], [line(" \n\t\u{00A0}", confidence: 1)]
        ]) == [primary])
    }

    @Test func agreementIsNotAWordListOrConfidenceHeuristic() {
        let primary = line("RIGHT", confidence: 1)
        let wrong = line("WRONG", confidence: 0.3)
        #expect(InkRecognitionConsensus.resolve([[primary], [wrong], [wrong]]) == [wrong])
    }

    @Test func linesResolveIndependentlyWithoutChangingTheirCountOrOrder() {
        let upper = line("first?", y: 20)
        let lower = line("second?", y: 80)
        let correctedUpper = line("first!", confidence: 0.9, y: 21)
        let correctedLower = line("second!", confidence: 0.95, y: 81)
        let result = InkRecognitionConsensus.resolve([
            [upper, lower],
            [correctedLower, correctedUpper, line("extra", y: 150)],
            [line("first!", confidence: 0.85, y: 19), line("second!", y: 79)]
        ])
        #expect(result == [correctedUpper, correctedLower])
    }

    @Test func repeatedWordsAtOtherPositionsCannotVoteForAnAnchor() {
        let primary = line("kept")
        #expect(InkRecognitionConsensus.resolve([
            [primary], [line("repeat", y: 80)], [line("repeat", y: 80)]
        ]) == [primary])
    }

    @Test func duplicateObservationsWithinOneRasterAreNotIndependentVotes() {
        let primary = line("kept")
        let duplicate = line("replacement")
        #expect(InkRecognitionConsensus.resolve([
            [primary], [duplicate, duplicate], [duplicate]
        ]) == [primary])
    }

    @Test func oneAlternativeCannotVoteForTwoOverlappingPrimaryAnchors() {
        let upper = line("upper", y: 20)
        let lower = line("lower", y: 30)
        let merged = line("merged", y: 25)
        #expect(InkRecognitionConsensus.resolve([
            [upper, lower], [merged], [merged]
        ]) == [upper, lower])
    }

    @Test func ambiguousLineDoesNotPreventAnIndependentLineFromResolving() {
        let ambiguous = line("kept", y: 20)
        let lower = line("old", y: 80)
        let corrected = line("new", confidence: 0.9, y: 81)
        #expect(InkRecognitionConsensus.resolve([
            [ambiguous, lower],
            [line("ambiguous"), line("ambiguous"), corrected],
            [line("ambiguous"), line("new", y: 79)]
        ]) == [ambiguous, corrected])
    }

    @Test func oneReadingAndEmptyPrimaryRemainExactlyAsTheyWere() {
        let original = [line("  Café\n", confidence: 0.123), line("case!", y: 70)]
        #expect(InkRecognitionConsensus.resolve([original]) == original)
        #expect(InkRecognitionConsensus.resolve([]).isEmpty)
        #expect(InkRecognitionConsensus.resolve([[], [line("new")], [line("new")]]).isEmpty)
    }

    @Test func normalizedKeysRetainTheChosenOriginalTextAndBox() {
        let primary = line("other")
        let composed = line("  Café\n au\t lait  ", confidence: 0.95, x: 11)
        let decomposed = line("Cafe\u{301} au lait", confidence: 0.9, x: 12)
        #expect(InkRecognitionConsensus.resolve([[primary], [composed], [decomposed]]) == [composed])
        #expect(InkRecognitionConsensus.resolve([
            [primary], [line("Note!")], [line("note!")]
        ]) == [primary])
        #expect(InkRecognitionConsensus.resolve([
            [primary], [line("Note!")], [line("Note")]
        ]) == [primary])
    }

    @Test func confidenceTiesPreferPrimaryThenTheEarlierAlternative() {
        let primary = line("word", confidence: 0.9)
        let second = line("word", confidence: 0.9, x: 11)
        #expect(InkRecognitionConsensus.resolve([[primary], [second]]) == [primary])
        let third = line("new", confidence: 0.9, x: 12)
        let earlier = line("new", confidence: 0.9, x: 11)
        #expect(InkRecognitionConsensus.resolve([[primary], [earlier], [third]]) == [earlier])
    }

    @Test func onlyFiniteConfidenceCanSupplyTheWinningObservation() {
        let primary = line("old")
        let finite = line("new", confidence: 0.1, x: 11)
        #expect(InkRecognitionConsensus.resolve([
            [primary], [line("new", confidence: .nan)], [finite]
        ]) == [finite])
        #expect(InkRecognitionConsensus.resolve([
            [primary], [line("new", confidence: .infinity)], [line("new", confidence: -.infinity)]
        ]) == [primary])
    }

    @Test func invalidAndAdjacentGeometryCannotReplaceThePrimary() {
        let primary = line("kept")
        let invalid = [
            line("new", x: .nan), line("new", y: .infinity),
            line("new", width: 0), line("new", height: -20),
            line("new", x: 1e308, width: 1e308),
            line("new", width: 1e308, height: 1e308),
            line("new", x: 110), line("new", y: 40), line("new", x: 45)
        ]
        for alternative in invalid {
            #expect(InkRecognitionConsensus.resolve([[primary], [alternative], [alternative]]) == [primary])
        }
        let invalidPrimary = line("kept", width: 0)
        #expect(InkRecognitionConsensus.resolve([
            [invalidPrimary], [line("new")], [line("new")]
        ]) == [invalidPrimary])
    }

    @Test func overlapThresholdIsInclusiveAndExtraReadingsCannotBreakTheBound() {
        let primary = line("kept", x: 0, width: 90)
        let boundary = line("new", x: 30, width: 90)
        #expect(InkRecognitionConsensus.resolve([[primary], [boundary], [boundary]]) == [boundary])
        #expect(InkRecognitionConsensus.resolve([
            [primary], [line("one", x: 0)], [line("two", x: 0)],
            [line("one", x: 0)], [line("one", x: 0)]
        ]) == [primary])
    }
}
