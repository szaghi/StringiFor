// Reference of the suite regex-ecma of oracle.py (issue #56): runs regular expressions through Node.js.
//
// Reads a JSON array of calls [how, pattern, flags, subject, start] from the file given as argument and writes a JSON array
// of results: "E" if the pattern does not compile with the flag u, null if it does not match, else the spans
// [first, end) of all the groups, in UTF-16 units, null for a group that did not match. The ill-formed bytes of a subject
// are lone surrogates (Python's surrogateescape), which the flag u treats as characters of their own. `start` is an
// index in UTF-16 units. fullmatch is the pattern followed by (?![^]), the end of the input whatever the flags.
import { readFileSync } from "node:fs";

const compiled = new Map();

function compile(how, pattern, flags) {
  const key = JSON.stringify([how, pattern, flags]);
  if (!compiled.has(key)) {
    let regex = null;
    try {
      regex = new RegExp(pattern, flags + "u"); // the pattern alone: the one below could balance a stray parenthesis
      const sticky = how === "search" ? "g" : "y";
      regex = new RegExp(how === "fullmatch" ? `(?:${pattern})(?![^])` : pattern, flags + "ud" + sticky);
    } catch (error) {
      if (!(error instanceof SyntaxError)) throw error;
      regex = null;
    }
    compiled.set(key, regex);
  }
  return compiled.get(key);
}

const calls = JSON.parse(readFileSync(process.argv[2], "utf8"));
const results = calls.map(([how, pattern, flags, subject, start]) => {
  const regex = compile(how, pattern, flags);
  if (regex === null) return "E";
  regex.lastIndex = start;
  const found = regex.exec(subject);
  return found === null ? null : found.indices.map((span) => span ?? null);
});
// the codepoints of the calls this Unicode version does not assign: a later one may
const text = calls.map(([, pattern, , subject]) => pattern + subject).join("");
const unassigned = [...new Set(text.match(/\p{Cn}/gu))].map((character) => character.codePointAt(0));
console.log(JSON.stringify({ unassigned, node: process.version, unicode: process.versions.unicode, results }));
