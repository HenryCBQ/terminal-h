import Foundation

enum CodeGrammars {
    static func grammar(for language: SyntaxLanguage) -> CodeGrammar? {
        switch language {
        case .swift: return swift
        case .javascript: return javascript
        case .typescript: return typescript
        case .python: return python
        case .go: return go
        case .rust: return rust
        case .c: return c
        case .cpp: return cpp
        case .java: return java
        case .kotlin: return kotlin
        case .csharp: return csharp
        case .ruby: return ruby
        case .php: return php
        case .sql: return sql
        case .lua: return lua
        case .dockerfile: return dockerfile
        case .makefile: return makefile
        default: return nil
        }
    }

    private static let doubleQuoted = QuoteRule(delimiter: CodeUnit.doubleQuote)
    private static let singleQuoted = QuoteRule(delimiter: CodeUnit.singleQuote)
    private static let characterQuoted = QuoteRule(delimiter: CodeUnit.singleQuote, characterLiteral: true)
    private static let slashComments = CodeGrammar.markers("//")
    private static let hashComments = CodeGrammar.markers("#")
    private static let commonConstants = "true false null nil"

    private static func cStyle(_ words: WordTable, quotes: [QuoteRule]) -> CodeGrammar {
        var grammar = CodeGrammar(words: words)
        grammar.lineComments = slashComments
        grammar.blockCommentOpen = CodeGrammar.marker("/*")
        grammar.blockCommentClose = CodeGrammar.marker("*/")
        grammar.quotes = quotes
        return grammar
    }

    static let swift: CodeGrammar = {
        var grammar = cStyle(
            WordTable([
                (
                    .keyword,
                    "associatedtype class deinit enum extension fileprivate func import init inout internal let "
                        + "open operator private precedencegroup protocol public rethrows static struct subscript "
                        + "typealias var break case catch continue default defer do else fallthrough for guard if in "
                        + "repeat return throw switch where while as is try throws async await actor some any self "
                        + "Self super convenience dynamic final indirect lazy mutating nonmutating optional override "
                        + "required unowned weak willSet didSet get set nonisolated isolated consuming borrowing "
                        + "package macro each"
                ),
                (.constant, "true false nil"),
            ]), quotes: [doubleQuoted])
        grammar.tripleQuotes = true
        grammar.atAttributes = true
        grammar.directives = .hashWord
        return grammar
    }()

    private static let javascriptKeywords =
        "break case catch class const continue debugger default delete do else export extends finally for "
        + "function if import in instanceof let new return super switch this throw try typeof var void while "
        + "with yield async await of static get set from as"

    static let javascript: CodeGrammar = {
        var grammar = cStyle(
            WordTable([
                (.keyword, javascriptKeywords),
                (.constant, "true false null undefined NaN Infinity"),
            ]),
            quotes: [
                doubleQuoted, singleQuoted,
                QuoteRule(delimiter: CodeUnit.backtick, multiline: true, interpolation: true),
            ])
        grammar.atAttributes = true
        return grammar
    }()

    static let typescript: CodeGrammar = {
        var grammar = javascript
        grammar.words = WordTable([
            (
                .keyword,
                javascriptKeywords
                    + " interface type enum implements namespace declare abstract readonly private public "
                    + "protected keyof infer is satisfies module override"
            ),
            (.type, "string number boolean any unknown never void object symbol bigint"),
            (.constant, "true false null undefined NaN Infinity"),
        ])
        return grammar
    }()

    static let python: CodeGrammar = {
        var grammar = CodeGrammar(
            words: WordTable([
                (
                    .keyword,
                    "and as assert async await break class continue def del elif else except finally for from "
                        + "global if import in is lambda nonlocal not or pass raise return try while with yield "
                        + "match case self cls"
                ),
                (.constant, "True False None"),
                (.type, "int float str bool bytes list dict set tuple object"),
            ]))
        grammar.lineComments = hashComments
        grammar.quotes = [doubleQuoted, singleQuoted]
        grammar.tripleQuotes = true
        grammar.atAttributes = true
        return grammar
    }()

    static let go: CodeGrammar = {
        cStyle(
            WordTable([
                (
                    .keyword,
                    "break case chan const continue default defer else fallthrough for func go goto if import "
                        + "interface map package range return select struct switch type var"
                ),
                (
                    .type,
                    "bool byte complex64 complex128 error float32 float64 int int8 int16 int32 int64 rune string "
                        + "uint uint8 uint16 uint32 uint64 uintptr any"
                ),
                (.constant, "true false nil iota"),
            ]),
            quotes: [
                doubleQuoted, characterQuoted, QuoteRule(delimiter: CodeUnit.backtick, escapes: false, multiline: true),
            ]
        )
    }()

    static let rust: CodeGrammar = {
        var grammar = cStyle(
            WordTable([
                (
                    .keyword,
                    "as async await break const continue crate dyn else enum extern fn for if impl in let loop "
                        + "match mod move mut pub ref return self Self static struct super trait type union unsafe "
                        + "use where while"
                ),
                (
                    .type,
                    "i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f32 f64 bool char str"
                ),
                (.constant, "true false None Some Ok Err"),
            ]),
            quotes: [QuoteRule(delimiter: CodeUnit.doubleQuote, multiline: true), characterQuoted])
        grammar.directives = .bracketAttribute
        grammar.bangMacros = true
        return grammar
    }()

    private static let cKeywords =
        "auto break case const continue default do else enum extern for goto if inline register restrict "
        + "return sizeof static struct switch typedef union volatile while"
    private static let cTypes =
        "char double float int long short signed unsigned void bool size_t ssize_t int8_t int16_t int32_t "
        + "int64_t uint8_t uint16_t uint32_t uint64_t"

    static let c: CodeGrammar = {
        var grammar = cStyle(
            WordTable([(.keyword, cKeywords), (.type, cTypes), (.constant, "true false NULL nullptr")]),
            quotes: [doubleQuoted, characterQuoted])
        grammar.directives = .preprocessor
        grammar.capitalizedTypes = false
        return grammar
    }()

    static let cpp: CodeGrammar = {
        var grammar = c
        grammar.words = WordTable([
            (
                .keyword,
                cKeywords
                    + " alignas alignof catch class constexpr consteval const_cast decltype delete dynamic_cast "
                    + "explicit export friend mutable namespace new noexcept operator private protected public "
                    + "reinterpret_cast static_assert static_cast template this throw try typeid typename using "
                    + "virtual override final co_await co_return co_yield concept requires"
            ),
            (.type, cTypes + " wchar_t char8_t char16_t char32_t auto"),
            (.constant, "true false NULL nullptr"),
        ])
        grammar.capitalizedTypes = true
        return grammar
    }()

    static let java: CodeGrammar = {
        var grammar = cStyle(
            WordTable([
                (
                    .keyword,
                    "abstract assert break case catch class const continue default do else enum extends final "
                        + "finally for goto if implements import instanceof interface native new package private "
                        + "protected public return static strictfp super switch synchronized this throw throws "
                        + "transient try volatile while var record sealed permits yield"
                ),
                (.type, "boolean byte char double float int long short void"),
                (.constant, "true false null"),
            ]), quotes: [doubleQuoted, characterQuoted])
        grammar.atAttributes = true
        grammar.tripleQuotes = true
        return grammar
    }()

    static let kotlin: CodeGrammar = {
        var grammar = cStyle(
            WordTable([
                (
                    .keyword,
                    "as break class continue do else for fun if in interface is object package return super this "
                        + "throw try typealias typeof val var when while by catch constructor delegate dynamic "
                        + "field file finally get import init param property receiver set setparam where actual "
                        + "abstract annotation companion const crossinline data enum expect external final infix "
                        + "inline inner internal lateinit noinline open operator out override private protected "
                        + "public reified sealed suspend tailrec vararg value"
                ),
                (.constant, "true false null"),
            ]), quotes: [doubleQuoted, characterQuoted])
        grammar.atAttributes = true
        grammar.tripleQuotes = true
        return grammar
    }()

    static let csharp: CodeGrammar = {
        var grammar = cStyle(
            WordTable([
                (
                    .keyword,
                    "abstract as base break case catch checked class const continue default delegate do else "
                        + "enum event explicit extern finally fixed for foreach goto if implicit in interface "
                        + "internal is lock namespace new operator out override params private protected public "
                        + "readonly ref return sealed sizeof stackalloc static struct switch this throw try typeof "
                        + "unchecked unsafe using virtual volatile while async await var get set init record "
                        + "where yield partial"
                ),
                (
                    .type,
                    "bool byte char decimal double float int long object sbyte short string uint ulong ushort void "
                        + "dynamic"
                ),
                (.constant, "true false null"),
            ]), quotes: [doubleQuoted, characterQuoted])
        grammar.directives = .preprocessor
        return grammar
    }()

    static let ruby: CodeGrammar = {
        var grammar = CodeGrammar(
            words: WordTable([
                (
                    .keyword,
                    "BEGIN END alias and begin break case class def defined do else elsif end ensure for if in "
                        + "module next not or redo rescue retry return self super then undef unless until when "
                        + "while yield require require_relative include extend attr_accessor attr_reader "
                        + "attr_writer private protected public lambda proc"
                ),
                (.constant, "true false nil"),
            ]))
        grammar.lineComments = hashComments
        grammar.blockCommentOpen = CodeGrammar.marker("=begin")
        grammar.blockCommentClose = CodeGrammar.marker("=end")
        grammar.quotes = [doubleQuoted, singleQuoted, QuoteRule(delimiter: CodeUnit.backtick)]
        grammar.atVariables = true
        return grammar
    }()

    static let php: CodeGrammar = {
        var grammar = cStyle(
            WordTable(
                caseInsensitive: true,
                [
                    (
                        .keyword,
                        "abstract and array as break callable case catch class clone const continue declare default "
                            + "do echo else elseif empty enddeclare endfor endforeach endif endswitch endwhile enum "
                            + "extends final finally fn for foreach function global goto if implements include "
                            + "include_once instanceof insteadof interface isset list match namespace new or print "
                            + "private protected public readonly require require_once return static switch throw trait "
                            + "try unset use var while xor yield"
                    ),
                    (.constant, "true false null"),
                ]), quotes: [doubleQuoted, singleQuoted])
        grammar.lineComments = CodeGrammar.markers("//", "#")
        grammar.dollar = .prefixedIdentifier
        return grammar
    }()

    static let sql: CodeGrammar = {
        var grammar = CodeGrammar(
            words: WordTable(
                caseInsensitive: true,
                [
                    (
                        .keyword,
                        "select from where and or not insert into values update set delete create table drop alter "
                            + "add column index view join inner left right full outer cross on as group by order having "
                            + "limit offset distinct union all case when then else end begin commit rollback "
                            + "transaction primary key foreign references unique default check constraint if exists "
                            + "in is like between asc desc with returning grant revoke database schema trigger "
                            + "procedure function return returns declare cascade natural using over partition window "
                            + "replace explain analyze vacuum pragma upsert conflict do nothing"
                    ),
                    (
                        .type,
                        "int integer bigint smallint tinyint serial bigserial real double float decimal numeric "
                            + "boolean bool char varchar text blob date time timestamp timestamptz interval uuid json "
                            + "jsonb bytea"
                    ),
                    (.constant, "true false null"),
                ]))
        grammar.lineComments = CodeGrammar.markers("--")
        grammar.blockCommentOpen = CodeGrammar.marker("/*")
        grammar.blockCommentClose = CodeGrammar.marker("*/")
        grammar.quotes = [
            QuoteRule(delimiter: CodeUnit.singleQuote, escapes: false, multiline: true, doubledEscape: true),
            QuoteRule(delimiter: CodeUnit.doubleQuote, escapes: false),
            QuoteRule(delimiter: CodeUnit.backtick, escapes: false),
        ]
        grammar.capitalizedTypes = false
        grammar.properties = false
        return grammar
    }()

    static let lua: CodeGrammar = {
        var grammar = CodeGrammar(
            words: WordTable([
                (
                    .keyword,
                    "and break do else elseif end for function goto if in local not or repeat return then until "
                        + "while self"
                ),
                (.constant, "true false nil"),
            ]))
        grammar.blockCommentOpen = CodeGrammar.marker("--[[")
        grammar.blockCommentClose = CodeGrammar.marker("]]")
        grammar.lineComments = CodeGrammar.markers("--")
        grammar.quotes = [doubleQuoted, singleQuoted]
        grammar.capitalizedTypes = false
        return grammar
    }()

    static let dockerfile: CodeGrammar = {
        var grammar = CodeGrammar(
            words: WordTable([
                (
                    .keyword,
                    "FROM RUN CMD LABEL MAINTAINER EXPOSE ENV ADD COPY ENTRYPOINT VOLUME USER WORKDIR ARG ONBUILD "
                        + "STOPSIGNAL HEALTHCHECK SHELL AS"
                )
            ]))
        grammar.lineComments = hashComments
        grammar.quotes = [doubleQuoted, singleQuoted]
        grammar.dollar = .shell
        grammar.capitalizedTypes = false
        grammar.properties = false
        return grammar
    }()

    static let makefile: CodeGrammar = {
        var grammar = CodeGrammar(
            words: WordTable([
                (
                    .keyword,
                    "ifeq ifneq ifdef ifndef else endif include sinclude define endef export unexport override "
                        + "vpath PHONY DEFAULT SUFFIXES PRECIOUS INTERMEDIATE SECONDARY DELETE_ON_ERROR ONESHELL SILENT"
                )
            ]))
        grammar.lineComments = hashComments
        grammar.quotes = [doubleQuoted, singleQuoted]
        grammar.dollar = .shell
        grammar.capitalizedTypes = false
        grammar.properties = false
        return grammar
    }()
}
