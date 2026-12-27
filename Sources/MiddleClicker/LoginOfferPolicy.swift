enum LoginOfferPolicy {
    static func shouldOffer(installed: Bool, enabled: Bool, needsApproval: Bool,
                            hasLegacyPreference: Bool, wasAsked: Bool) -> Bool {
        installed && !enabled && !needsApproval && !hasLegacyPreference && !wasAsked
    }
}
