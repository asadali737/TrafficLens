//
//  MapLocalRuleTests.swift
//  RuleEngineTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
import FlowStore
import RuleEngine

// MARK: - Pattern kind

@Test(arguments: MapLocalPatternKind.allCases)
func patternKindIdentifierMatchesRawValue(_ kind: MapLocalPatternKind) {
    #expect(kind.id == kind.rawValue, "Pattern kind id should equal its raw value")
}

@Test(arguments: [
    (MapLocalPatternKind.wildcard, "Wildcard"),
    (MapLocalPatternKind.regex, "Regular Expression")
])
func patternKindTitleMatchesDisplayName(_ pair: (MapLocalPatternKind, String)) {
    #expect(pair.0.title == pair.1, "Unexpected title for \(pair.0)")
}

// MARK: - Source

@Test(arguments: MapLocalSource.allCases)
func sourceIdentifierMatchesRawValue(_ source: MapLocalSource) {
    #expect(source.id == source.rawValue, "Source id should equal its raw value")
}

@Test(arguments: [
    (MapLocalSource.message, "Edited HTTP Message"),
    (MapLocalSource.file, "Local File"),
    (MapLocalSource.directory, "Local Directory")
])
func sourceTitleMatchesDisplayName(_ pair: (MapLocalSource, String)) {
    #expect(pair.0.title == pair.1, "Unexpected title for \(pair.0)")
}

// MARK: - Directory source matching

@Test func directorySourceMatchesByPrefix() {
    let rule = MapLocalRule(
        name: "Assets",
        pattern: "https://example.com/assets/*",
        source: .directory,
        directoryPath: "/tmp/assets"
    )
    #expect(rule.matches(url: "https://example.com/assets/users/1.json", method: "GET"))
    #expect(rule.matches(url: "https://example.com/assets/", method: "GET"))
    #expect(rule.matches(url: "https://example.com/other/1.json", method: "GET") == false)
}

@Test func directorySourceMatchingIsCaseInsensitive() {
    let rule = MapLocalRule(
        name: "Assets",
        pattern: "https://example.com/assets/*",
        source: .directory,
        directoryPath: "/tmp/assets"
    )
    #expect(rule.matches(url: "HTTPS://EXAMPLE.COM/ASSETS/logo.png", method: "GET"))
}

@Test func directorySourceRespectsMethodFilter() {
    let rule = MapLocalRule(
        name: "Assets",
        pattern: "https://example.com/assets/*",
        method: "POST",
        source: .directory,
        directoryPath: "/tmp/assets"
    )
    #expect(rule.matches(url: "https://example.com/assets/a.txt", method: "POST"))
    #expect(rule.matches(url: "https://example.com/assets/a.txt", method: "GET") == false)
}

@Test func directorySourceIgnoresPatternKind() {
    let rule = MapLocalRule(
        name: "Assets",
        pattern: "https://example.com/assets/*",
        patternKind: .regex,
        source: .directory,
        directoryPath: "/tmp/assets"
    )
    #expect(rule.matches(url: "https://example.com/assets/a.txt", method: "GET"))
}

@Test func directorySourceDropsQueryWhenIncludeQueryIsFalse() {
    let rule = MapLocalRule(
        name: "Assets",
        pattern: "https://example.com/assets/*",
        includeQuery: false,
        source: .directory,
        directoryPath: "/tmp/assets"
    )
    #expect(rule.matches(url: "https://example.com/assets/a.txt?cache=1", method: "GET"))
}

@Test func directorySourceDoesNotMatchWhenDisabled() {
    let rule = MapLocalRule(
        isEnabled: false,
        name: "Assets",
        pattern: "https://example.com/assets/*",
        source: .directory,
        directoryPath: "/tmp/assets"
    )
    #expect(rule.matches(url: "https://example.com/assets/a.txt", method: "GET") == false)
}

// MARK: - directoryPrefix

@Test(arguments: [
    ("https://example.com/assets/*", "https://example.com/assets/"),
    ("https://example.com/assets/", "https://example.com/assets/"),
    ("https://example.com/assets", "https://example.com/assets/"),
    ("https://example.com/assets/*/nested", "https://example.com/assets/")
])
func directoryPrefixNormalizesTrailingSlash(_ pair: (String, String)) {
    let rule = MapLocalRule(name: "Prefix", pattern: pair.0, source: .directory)
    #expect(rule.directoryPrefix == pair.1)
}

// MARK: - urlWithoutQuery

@Test func urlWithoutQueryStripsQueryString() {
    #expect(MapLocalRule.urlWithoutQuery("https://example.com/a?b=1") == "https://example.com/a")
}

@Test func urlWithoutQueryStripsFragment() {
    #expect(
        MapLocalRule.urlWithoutQuery("https://example.com/a#section") == "https://example.com/a",
        "Fragments should be stripped from the matched URL"
    )
}

@Test func urlWithoutQueryStripsFragmentBeforeQuery() {
    #expect(MapLocalRule.urlWithoutQuery("https://example.com/a#section?b=1") == "https://example.com/a")
}

@Test func urlWithoutQueryStripsQueryBeforeFragment() {
    #expect(MapLocalRule.urlWithoutQuery("https://example.com/a?b=1#section") == "https://example.com/a")
}

@Test func urlWithoutQueryLeavesPlainURLsUnchanged() {
    #expect(MapLocalRule.urlWithoutQuery("https://example.com/a") == "https://example.com/a")
}

@Test func fragmentIsIgnoredWhenIncludeQueryIsFalse() {
    let rule = MapLocalRule(name: "No Query", pattern: "https://example.com/a", includeQuery: false)
    #expect(rule.matches(url: "https://example.com/a#section", method: "GET"))
}

// MARK: - normalizedPattern

@Test func normalizedPatternTrimsAndLowercases() {
    let rule = MapLocalRule(name: "Normalized", pattern: "  HTTPS://Example.com/API/*  ")
    #expect(rule.normalizedPattern == "https://example.com/api/*")
}

// MARK: - host

@Test func hostIsNilForRelativePatterns() {
    let rule = MapLocalRule(name: "Relative", pattern: "/api/*")
    #expect(rule.host == nil)
}

@Test func hostIsNilForWildcardHosts() {
    let rule = MapLocalRule(name: "Wildcard", pattern: "https://*.example.com/*")
    #expect(rule.host == nil)
}

@Test func hostIsExtractedFromAbsolutePatterns() {
    #expect(MapLocalRule(name: "HTTP", pattern: "http://example.com/*").host == "example.com")
    #expect(MapLocalRule(name: "HTTPS", pattern: "https://api.example.com/v1/*").host == "api.example.com")
}

// MARK: - WildcardMatcher

@Test func wildcardMatcherHandlesStarAndQuestion() {
    #expect(WildcardMatcher.matches(pattern: "*", value: "anything"))
    #expect(WildcardMatcher.matches(pattern: "a?c", value: "abc"))
    #expect(WildcardMatcher.matches(pattern: "a?c", value: "ac") == false)
    #expect(WildcardMatcher.matches(pattern: "abc", value: "abc"))
    #expect(WildcardMatcher.matches(pattern: "abc", value: "abd") == false)
}
