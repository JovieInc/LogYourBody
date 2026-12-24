//
// HomeV2OnboardingViews.swift
// LogYourBody
//
import SwiftUI

extension LegalDocumentView.LegalDocumentType: Identifiable {
    public var id: String { String(describing: self) }
}

enum HomeV2OnboardingCopy {
    static let brand = "LogYourBody"
    static let included = [
        "Unlimited progress photos and compare",
        "Body-fat, lean mass and FFMI trends",
        "Phase insights that tell you when to stop cutting"
    ]
}
