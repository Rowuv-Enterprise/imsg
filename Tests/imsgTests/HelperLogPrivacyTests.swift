import Foundation
import Testing

private let allowedLogObjects: [String] = [
  #"^logRef\(.+\)$"#,
  #"^logReason\(.+\)$"#,
  #"^NSStringFromClass\(.+\)$"#,
  #"^result \? NSStringFromClass\(\[result class\]\) : @"\(nil\)"$"#,
  #"^\[\[NSProcessInfo processInfo\] processName\]$"#,
  #"^\w+ \? @"YES" : @"NO"$"#,
  #"^bundleIdentifier \?: @"\(none\)"$"#,
  #"^prepErr \?: @"unknown"$"#,
  #"^(chatClass|action|uuid|name|failure|inPath|claimPath)$"#,
  #"^k(CommandFile|ResponseFile|RpcInDir|RpcOutDir)$"#,
  #"^(secureDirError\.localizedDescription|legacyErr\.domain|err\.domain)$"#,
]

private func logCallArguments(in source: String) -> [[String]] {
  let characters = Array(source)
  var calls: [[String]] = []
  let pattern = try! NSRegularExpression(pattern: #"\b(debugLog|NSLog)\s*\("#)
  let whole = NSRange(source.startIndex..<source.endIndex, in: source)
  for match in pattern.matches(in: source, range: whole) {
    let start = Range(match.range, in: source)!
    let prefix = source[..<start.lowerBound].suffix(12)
    if prefix.hasSuffix("static void ") { continue }
    var index = source.distance(from: source.startIndex, to: start.upperBound)
    var depth = 1
    var inString = false
    var current = ""
    var arguments: [String] = []
    while index < characters.count, depth > 0 {
      let character = characters[index]
      if inString {
        current.append(character)
        if character == "\\", index + 1 < characters.count {
          current.append(characters[index + 1])
          index += 1
        } else if character == "\"" {
          inString = false
        }
      } else if character == "\"" {
        inString = true
        current.append(character)
      } else if "([{".contains(character) {
        depth += 1
        current.append(character)
      } else if ")]}".contains(character) {
        depth -= 1
        if depth > 0 { current.append(character) }
      } else if character == ",", depth == 1 {
        arguments.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
        current = ""
      } else {
        current.append(character)
      }
      index += 1
    }
    arguments.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
    calls.append(arguments)
  }
  return calls
}

private func formatSpecifiers(in format: String) -> [String] {
  let pattern = try! NSRegularExpression(
    pattern: #"%(?:%|[-+ #0]*\d*(?:\.\d+)?(?:hh|h|ll|l|z|t|q)?[@dDiuUxXfFeEgGcCsSp])"#)
  let whole = NSRange(format.startIndex..<format.endIndex, in: format)
  return pattern.matches(in: format, range: whole)
    .map { String(format[Range($0.range, in: format)!]) }
    .filter { $0 != "%%" }
}

func helperLogLinesPrintingRawObjects(in source: String) -> [String] {
  var offending: [String] = []
  for arguments in logCallArguments(in: stripObjectiveCComments(source)) {
    let line = arguments.joined(separator: ", ")
    let specifiers = formatSpecifiers(in: arguments[0])
    let values = Array(arguments.dropFirst())
    guard specifiers.count == values.count else {
      offending.append(line)
      continue
    }
    for (specifier, value) in zip(specifiers, values) where specifier == "%@" {
      let allowed = allowedLogObjects.contains {
        value.range(of: $0, options: .regularExpression) != nil
      }
      if !allowed {
        offending.append(line)
        break
      }
    }
  }
  return offending
}

@Test
func helperLogLinesPrintOnlyIdsLengthsAndConstants() throws {
  let source = try injectedHelperSource()
  #expect(logCallArguments(in: stripObjectiveCComments(source)).count > 80)
  #expect(helperLogLinesPrintingRawObjects(in: source) == [])
}

@Test
func helperLogCheckReportsALineThatPrintsMessageTextOrParameters() {
  let source = """
    debugLog(@"handleSendReaction: target=%@ type=%lld body=%@",
             logRef(associatedRef), associatedType, quoted);
    debugLog(@"handleTyping: enter handle=%@ params=%@", logRef(handle), params);
    NSLog(@"[imsg-bridge] Marked all messages as read for %@", handle);
    debugLog(@"handleRead: chat=%@ unread=%lu", chatGuid);
    """
  #expect(helperLogLinesPrintingRawObjects(in: source).count == 4)
}

@Test
func helperLogCheckAcceptsIdOnlyLines() {
  let source = """
    debugLog(@"handleSendReaction: target=%@ type=%lld range={%lu,%lu} bodyLength=%lu",
             logRef(associatedRef), associatedType,
             (unsigned long)targetRange.location, (unsigned long)targetRange.length,
             (unsigned long)quoted.length);
    debugLog(@"handleTyping: exception=%@ at 100%%", logReason(exception.reason));
    NSLog(@"[imsg-bridge] Chat found: class=%@, guid=%@, supportsTyping=%@",
          chatClass, logRef(chatGUID), supportsTyping ? @"YES" : @"NO");
    debugLog(@"bootstrap complete");
    """
  #expect(helperLogLinesPrintingRawObjects(in: source) == [])
}
