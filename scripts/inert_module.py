#!/usr/bin/env python3
"""A framework that iOS 15 does not have, as a module whose types are all there and do nothing.

Apps for iOS 16 mention AppIntents, Charts and ActivityKit in their own types: an app entity is also a plain struct of the app, a
screen holds a chart. Without the framework those types cannot be made, and the app ends far from any intent or chart. The public
interface in Apple's SDK says what there is; this writes Swift source for it. Functions answer with nothing: nil, an empty list, an
error where they can throw one. shims/older15/inert/<module>More.swift has what has to do more; what is declared there is left out here.

What cannot be written that way (it is not much) is dropped, declaration by declaration, by asking the compiler.
"""
import hashlib
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SHIMS = ROOT / 'shims/older15/inert'
OUTPUT = ROOT / 'build/ios15/inert'
DROP_ATTRIBUTES = re.compile(r'@(?:_projectedValueProperty\([^)]*\)|[\w]+::\w*(?:Parameter|Property|Dependency)(?:<(?:[^<>]|<[^<>]*>)*>)?(?= )|_typeEraser\([^)]*\)|_documentation\([^)]*\)|_implementationOnly|_hasMissingDesignatedInitializers|_inheritsConvenienceInitializers|_originallyDefinedIn\([^)]*\)|_Concurrency\.|usableFromInline(?= *$)|_specialize\([^)]*\)|_nonoverride|inline\([^)]*\)|inlinable|export\([^)]*\)|_alwaysEmitIntoClient|backDeployed\([^)]*\)|_semantics\([^)]*\)|_transparent|_effects\([^)]*\)|_disallowFeatureSuppression\([^)]*\)|_allowFeatureSuppression\([^)]*\)) *')
ACCESSOR = re.compile(r'^(?:@\w+(?:\([^)]*\))? )*(?:mutating |nonmutating |nonisolated )*(get|set|_read|_modify|unsafeAddress|unsafeMutableAddress)((?: async)?(?: throws(?:\([^)]*\))?)?)$')
KINDS = r'(struct|class|enum|protocol|extension|func|init|var|let|subscript|typealias|case|associatedtype|macro|actor|deinit|precedencegroup|operator|import)'
MODIFIERS = r'(?:(?:@[\w.:]+(?:<(?:[^<>]|<[^<>]*>)*>)?(?:\((?:[^()]|\([^()]*\))*\))?|public|open|internal|package|private|fileprivate|final|static|class(?= (?:func|var|let|subscript))|mutating|nonmutating|nonisolated(?:\(unsafe\))?|override|convenience|required|indirect|lazy|weak|unowned(?:\(\w+\))?|dynamic|prefix|postfix|infix|consuming|borrowing|isolated|distributed|optional) +)*'
HEAD = re.compile(r'^' + MODIFIERS + KINDS + r'\b')


def interface(module):
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()
    path = Path(sdk) / ('System/Library/Frameworks/%s.framework/Modules/%s.swiftmodule/arm64e-apple-ios.swiftinterface' % (module, module))
    return path.read_text()


class Node:
    """A declaration: its line, and for one with braces what is in them (nodes, or the text of a body)."""
    def __init__(self, line, kind, attributes):
        self.line, self.kind, self.attributes, self.children, self.body = line, kind, attributes, None, None


def parse(lines, at=0):
    nodes, attributes = [], []
    while at < len(lines):
        line = lines[at].strip()
        at += 1
        if not line or line.startswith('//'):
            continue
        if line == '}':
            return nodes, at
        if line.startswith('#'):
            if line.startswith('#if'):              # the first branch, which is the one for a compiler of today
                depth, start = 1, at
                first, taking = [], True
                while depth:
                    inner = lines[at].strip()
                    at += 1
                    if inner.startswith('#if'):
                        depth += 1
                    elif inner.startswith('#endif'):
                        depth -= 1
                    elif depth == 1 and inner.startswith('#else'):
                        taking = False
                        continue
                    if depth and taking:
                        first.append(lines[at - 1])
                nodes += parse(first)[0]
            continue
        match = HEAD.match(line)
        if not match:
            if line.startswith('@'):
                attributes.append(line)
            continue
        node = Node(line, match[1], attributes)
        attributes = []
        if line.endswith('{'):
            if node.kind in ('func', 'init', 'subscript', 'var', 'deinit', 'macro'):
                depth, body = 1, []
                while depth:
                    text = lines[at]
                    at += 1
                    bare = re.sub(r'"(?:[^"\\]|\\.)*"', '""', text)
                    depth += bare.count('{') - bare.count('}')
                    if depth:
                        body.append(text)
                plain = [t for t in body if not re.match(r'\s*@available\([^\n]*\)\s*$', t)]
                node.body = plain
            else:
                node.children, at = parse(lines, at)
        elif re.search(r'\{ *\}$', line) and node.kind in ('extension', 'struct', 'class', 'enum', 'protocol'):
            node.line, node.children = re.sub(r'\{ *\}$', '{', line), []
        elif re.search(r'\{.*\}$', line) and node.kind in ('var', 'subscript', 'func', 'init'):
            node.body = 'inline'
        nodes.append(node)
    return nodes, at


# A type for "some protocol", where no plain one of the module will do. SELF is the type at hand, or what its builder builds for.
SOME = {'ResolverSpecification': 'EmptyResolverSpecification<SELF>', 'ParameterSummary': 'IntentParameterSummary<SELF>',
        'IntentResult': 'IntentResultContainer<Swift::Never, Swift::Never, Swift::Never, Swift::Never>',
        'ShowsSnippetView': 'IntentResultContainer<Swift::Never, Swift::Never, _SnippetViewContainer, Swift::Never>',
        'AppShortcutOptionsCollectionSpecification': 'EncoreOptions<Value>', 'WidgetConfiguration': 'EmptyWidgetConfiguration', 'ControlWidgetTemplate': 'EmptyControlWidgetTemplate', 'ControlWidgetConfiguration': 'EmptyControlWidgetConfiguration', 'ChartContent': 'BuilderEmpty', 'Chart3DContent': 'BuilderEmpty'}
# Property wrappers that apps use in types of their own, outside of any intent: what is put in comes out again.
STORED = {'EntityProperty', 'IntentParameter', 'AppDependency'}
# How a class of the system is made.
SUPER = {'UIViewController': 'super.init(nibName: nil, bundle: nil)', **dict.fromkeys(('UIView', 'UIControl', 'UIButton'), 'super.init(frame: .zero)')}
BUILDS = {'ResolverSpecificationBuilder': 'Property', 'ParameterSummaryBuilder': 'Intent'}


class Writer:
    def __init__(self, module, skip, dropped, plain):
        self.module, self.skip, self.dropped, self.plain, self.out, self.owner, self.number = module, skip, dropped, plain, [], {}, 0
        self.leaf, self.bodied = set(), set()

    def emit(self, text, node_id):
        for line in text.split('\n'):
            self.out.append(line)
            self.owner[len(self.out)] = node_id

    def clean(self, line):
        line = DROP_ATTRIBUTES.sub('', line).replace('@_functionBuilder', '@resultBuilder')
        line = re.sub(r'\bopen (?=(?:class|func|var|init))', 'public ', line)
        line = re.sub(r'\b(?:package|internal) (?=\w)', 'public ', line) if ' init' not in line[:40] else line
        return line.replace('.%s::' % self.module, '.')

    def name(self, node):
        m = re.search(r'\b(?:struct|class|enum|protocol|actor|typealias|func|var|let)\s+`?([\w]+)', node.line)
        return m[1] if m else ''

    def write(self, nodes, context, extended='', frozen=False, chain=()):
        for node in nodes:
            self.number += 1
            ident = self.number
            line = self.clean(node.line)
            if ident in self.dropped or node.kind in ('macro', 'deinit', 'import') or '@_opaqueReturnTypeOf' in line or 'unavailable' in ' '.join(node.attributes) and '(iOS, unavailable' in ' '.join(node.attributes):
                self.count(node)
                continue
            name = self.name(node)
            if context == 'file' and name in self.skip or '%s.%s' % (extended, name) in self.skip or '%s.%s' % (re.split('[.:]+', extended)[-1], name) in self.skip:
                self.count(node)
                continue
            keep = [a for a in (self.clean(a).strip() for a in node.attributes) if re.match(r'@(?:propertyWrapper|dynamicMemberLookup|dynamicCallable|resultBuilder|frozen|objc|globalActor|discardableResult|_disfavoredOverload|MainActor|preconcurrency|_silgen_name)', a)]
            pre = ' '.join(keep) + (' ' if keep else '')
            if node.children is not None:
                here = 'protocol' if node.kind == 'protocol' else node.kind
                target = name
                if node.kind == 'extension':
                    m = re.match(r'.*?extension\s+([\w.:]+)', line)
                    if m and 'extension.' + re.split(r'[.:]+', m[1])[-1] in self.skip and ' : ' not in line.split('{')[0].split(' where ')[0]:
                        self.count(node)
                        continue
                    target = re.sub(r'\w+::', '', m[1]) if m else ''
                    target = target.split('.', 1)[1] if target.split('.')[0] in (self.module, 'Swift', 'SwiftUI', 'SwiftUICore', 'Foundation') and '.' in target else target
                self.emit(pre + line, ident)
                if node.kind == 'class' and name in STORED:
                    self.emit('  fileprivate var encoreStored: Any?', ident)
                if '@resultBuilder' in line or '@resultBuilder' in pre:      # the real ones may be in an extension, or not be expressible
                    self.emit('  @_disfavoredOverload static func buildBlock(_ encoreInert: EncoreInertError) {}', ident)
                self.write(node.children, here, target if node.kind == 'extension' else (extended + '.' + name if extended else name), '@frozen' in line or '@frozen' in pre, chain + (node,))
                if node.kind == 'class' and name not in self.empty:
                    parent = self.parents.get(name)
                    if parent in self.classes:
                        self.emit('  %sinit(encoreInert: Void) { super.init(%s) }' % ('' if parent in self.empty else 'override ', '' if parent in self.empty else 'encoreInert: ()'), ident)
                    elif not parent:
                        self.emit('  init(encoreInert: Void) {}', ident)
                self.emit('}', ident)
                continue
            self.leaf.add(ident)
            if isinstance(node.body, list) or node.body == 'inline':
                self.bodied.add(ident)
            if ident in self.plain and node.body is not None:
                node = Node(node.line, node.kind, node.attributes)
                line = re.sub(r'\s*\{(?:.*\})?$', '', line)
                if node.kind in ('var', 'subscript'):
                    node.body = ['get']
                    line += ' {'
            self.member(node, pre + line, context, extended, frozen, ident, chain)

    def count(self, node):
        for child in node.children or []:
            self.number += 1
            self.count(child)

    def answer(self, type_, throws, context, extended):
        type_ = type_.strip()
        if type_ == 'Swift::Never' and not throws:
            return 'fatalError()'
        if throws and not re.search(r'\bsome\b', type_):
            return 'throw EncoreInertError()'
        if throws:
            return 'if true { throw EncoreInertError() }; return ' + self.answer(type_, False, context, extended)
        if re.match(r'(?:some|\(some)\b', type_) or ' some ' in ' ' + type_:
            wanted = re.sub(r'\w+::', '', type_)
            if re.match(r'some (?:\w+\.)*View\b', wanted):
                return 'self' if extended == 'View' else 'EmptyView()'
            m = re.match(r'some (?:\w+\.)*(\w+)', wanted)
            if m and extended == m[1]:
                return 'self'
            if m and m[1] in SOME:
                return '(encoreInert() as %s)' % SOME[m[1]].replace('SELF', BUILDS.get(extended.split('.')[-1], 'Self'))
            if m and m[1] in self.examples:
                return '(encoreInert() as %s)' % self.examples[m[1]]
            return 'encoreSome%s()' % (m[1] if m else 'Any')
        return 'encoreInert()'

    def member(self, node, line, context, extended, frozen, ident, chain):
        kind = node.kind
        if context == 'protocol' or kind in ('case', 'typealias', 'associatedtype', 'operator', 'precedencegroup'):
            if isinstance(node.body, list):
                line = line[:-1].rstrip() + ' { ' + ' '.join(t.strip() for t in node.body) + ' }'
            self.emit(line, ident)
            return
        if kind == 'let' or kind == 'var' and node.body is None:
            if frozen and 'static' not in line:
                self.emit(line, ident)
                return
            m = re.match(r'(.*?)\b(?:let|var)\s+(`?\w+`?)\s*:\s*(.*)$', line)
            type_ = m[3].split(' = ')[0]
            line = '%svar %s: %s' % (m[1].replace('weak ', '').replace('lazy ', ''), m[2], type_)
            accessors = ['get'] + (['set'] if kind == 'var' else [])
            self.accessors(line, type_, accessors, context, extended, ident, 'static' in m[1])
            return
        if kind == 'var':
            if node.body != 'inline' and any(ACCESSOR.match(self.clean(t).strip()) for t in node.body) and not all(ACCESSOR.match(self.clean(t).strip()) for t in node.body):
                node.body = [re.sub(ACCESSOR.pattern[1:-1], lambda m: m[0] + (' { encoreInert() }' if m[1] == 'get' else ' {}'), t.strip()) if ACCESSOR.match(self.clean(t).strip()) else t for t in node.body]
                self.emit(line + '\n' + '\n'.join(self.clean(t) for t in node.body) + '\n}', ident)
                return
            if node.body == 'inline' or not all(ACCESSOR.match(self.clean(t).strip()) for t in node.body):
                body = '' if node.body == 'inline' else '\n' + '\n'.join(self.clean(t) for t in node.body) + '\n}'
                self.emit(line + body, ident)
                return
            m = re.match(r'(.*?)\bvar\s+(`?\w+`?)\s*:\s*(.*?)\s*\{$', line)
            self.accessors(line[:-1].rstrip(), m[3] if m else 'Any', [self.clean(t).strip() for t in node.body], context, extended, ident, 'static' in line)
            return
        if kind == 'subscript':
            if node.body and node.body != 'inline' and all(ACCESSOR.match(self.clean(t).strip()) for t in node.body):
                m = re.search(r'->\s*(.*?)(?:\s+where\b.*)?\s*\{$', line)
                self.accessors(line[:-1].rstrip(), m[1], [self.clean(t).strip() for t in node.body], context, extended, ident, 'static' in line)
            else:
                self.emit(line + ('\n' + '\n'.join(node.body) + '\n}' if isinstance(node.body, list) else ''), ident)
            return
        if node.body is not None:
            self.emit(line + ('' if node.body == 'inline' else '\n' + '\n'.join(self.clean(t) for t in node.body) + '\n}'), ident)
            return
        if kind == 'init':
            failable = re.search(r'\binit[?!]', line)
            inclass = context == 'class' or context == 'extension' and 'convenience' in line
            throws = re.match(r'\)\s*(?:async\s+)?throws\b', self.signature(line, 'init'))
            if failable:
                body = 'return nil'
            elif throws:
                body = 'throw EncoreInertError()'
            elif context == 'class' and 'convenience' not in line:
                parent = self.parents.get(extended.split('.')[-1])
                body = SUPER.get(parent, 'super.init()' if parent else '') if parent not in self.classes else 'super.init()' if parent in self.empty else 'super.init(encoreInert: ())'
            elif inclass:
                body = 'self.init()' if extended.split('.')[-1] in self.empty else 'self.init(encoreInert: ())'
            elif frozen or context in ('enum', 'extension'):
                body = 'self = encoreInert()'
            else:
                body = ''
            if extended.split('.')[-1] in STORED and body.startswith('self.init') and re.search(r'\bdefault defaultValue: (?:_const )?(?!@)', line):
                body += '; encoreStored = defaultValue'
            self.emit(line + ' { %s }' % body, ident)
            return
        if kind == 'func':
            tail = re.search(r'\)\s*((?:async\s*)?(?:(?:re)?throws(?:\([^)]*\))?\s*)?)(?:->\s*(.*?))?(?:\s+where\b.*)?$', self.signature(line))
            type_, throws = (tail[2] or 'Void', 'throws' in tail[1] and 'rethrows' not in tail[1]) if tail else ('Void', False)
            if type_ in ('Void', 'Swift::Void', '()') and not throws:
                self.emit(line + ' {}', ident)
            elif type_ == 'Swift::Never':
                self.emit(line + ' { fatalError() }', ident)
            else:
                self.emit(line + ' { %s }' % self.answer(type_, throws, context, extended), ident)

    @staticmethod
    def signature(line, kind='func '):
        """The part of a function after its own parameter list, with the list's closing parenthesis in front."""
        start, depth = re.search(r'\b' + kind, line).start(), 0
        at = line.index('(', start)
        for i in range(at, len(line)):
            depth += {'(': 1, ')': -1}.get(line[i], 0)
            if not depth:
                return line[i:]
        return line

    def accessors(self, head, type_, accessors, context, extended, ident, static):
        if extended.split('.')[-1] in STORED and re.search(r'\bvar wrappedValue\b', head):
            self.emit(head + ' { get { encoreStored as? %s ?? encoreInert() } set { encoreStored = newValue } }' % type_, ident)
            return
        parts = []
        for a in accessors:
            m = ACCESSOR.match(a)
            if m[1] == 'get':
                parts.append('%s { %s }' % (a, self.answer(type_, 'throws' in m[2], context, extended)))
            elif m[1] == 'set':
                parts.append('%s {}' % a)
        own = re.sub(r'\w+::|\w+\.(?=\w)', '', type_)
        if static and accessors == ['get'] and own == extended.split('.')[-1] and own in self.classes:
            self.emit(head + ' { get { %s_shared } }' % own, ident)
            self.shared.add(own)
            return
        self.emit(head + ' { ' + ' '.join(parts) + ' }', ident)


PRELUDE = '''
struct EncoreInertError: Error {}
protocol EncoreInert { static var encoreInert: Self { get } }
/// A value that says nothing: nil, an empty text or list, zero.
func encoreInert<T>() -> T {
    if let type = T.self as? any ExpressibleByNilLiteral.Type { func none<N: ExpressibleByNilLiteral>(_ t: N.Type) -> Any { N(nilLiteral: ()) as Any }
        return withUnsafeTemporaryAllocation(of: T.self, capacity: 1) { p in
            func put<N: ExpressibleByNilLiteral>(_ t: N.Type) { UnsafeMutableRawPointer(p.baseAddress!).assumingMemoryBound(to: N.self).initialize(to: N(nilLiteral: ())) }
            put(type)
            return p.baseAddress!.move()
        } }
    if let type = T.self as? any RangeReplaceableCollection.Type { func empty<C: RangeReplaceableCollection>(_ t: C.Type) -> Any { C() }
        if let value = empty(type) as? T { return value } }
    if let type = T.self as? any ExpressibleByIntegerLiteral.Type { func zero<N: ExpressibleByIntegerLiteral>(_ t: N.Type) -> Any { 0 as N }
        if let value = zero(type) as? T { return value } }
    if let type = T.self as? any ExpressibleByStringLiteral.Type { func text<S: ExpressibleByStringLiteral>(_ t: S.Type) -> Any { "" as! S.StringLiteralType as Any }
        if let value = String() as? T { return value }
        func made<S: ExpressibleByStringLiteral>(_ t: S.Type) -> Any? { (String() as? S.StringLiteralType).map { S(stringLiteral: $0) } }
        if let value = made(type) as? T { return value } }
    if let type = T.self as? any EncoreInert.Type { func own<I: EncoreInert>(_ t: I.Type) -> Any { I.encoreInert }
        if let value = own(type) as? T { return value } }
    return withUnsafeTemporaryAllocation(of: T.self, capacity: 1) { p in
        memset(p.baseAddress!, 0, MemoryLayout<T>.size)
        return p.baseAddress!.move()
    }
}
'''


def present(module):
    """The types of a framework that iOS 15 has, but not all of: those stay the system's."""
    folder = Path(os.environ.get('ENCORE_IOS15_TBDS', str(ROOT / 'build/ios15/19G71/tbds')))
    file = folder / (module + '.tbd')
    names = re.findall(r'_(\$s[\w$]+M[np])\b', file.read_text()) if file.exists() else []
    text = subprocess.run(['xcrun', 'swift-demangle', '--compact'], input='\n'.join(names), capture_output=True, text=True).stdout
    return set(re.findall(r'(?:nominal type|protocol) descriptor for %s\.(\w+)$' % module, text, re.M))


def compiler(module, sdk):
    return ['xcrun', '--sdk', 'iphoneos', 'swiftc', '-sdk', sdk, '-target', 'arm64-apple-ios16.0', '-target-cpu', 'apple-a9', '-swift-version', '5',
            '-enable-library-evolution', '-parse-as-library', '-suppress-warnings', '-module-name', module, '-Xfrontend', '-disable-availability-checking',
            '-Xfrontend', '-disable-cross-import-overlays', '-Xfrontend', '-disable-autolink-frameworks', '-I', OUTPUT]


def shown(lines):
    """What a view tells SwiftUI about itself has to be true: memory of zeros in its place ended Salt Player at its charts on iOS 15 (issue 250).
    Such a view is an empty place: it keeps the size it is given."""
    out = [re.sub(r'(static func (_makeView|_makeViewList)\(view: SwiftUICore::_GraphValue<.*>, inputs: [\w:]+\) -> [\w:]+) \{ encoreInert\(\) \}',
                  r'\1 { encoreClear\2(view[\\.encoreClear], inputs) }', line) for line in lines]
    out = [re.sub(r'(static func _viewListCount\(inputs: [\w:]+\) -> [\w:]+\?) \{ encoreInert\(\) \}', r'\1 { encoreClear_viewListCount(Color.self, inputs) }', line) for line in out]
    # Through a type parameter: asked directly, Color answers with what every view has, which needs a body.
    return out + ['extension SwiftUICore::View { nonisolated fileprivate var encoreClear: Color { Color.clear } }',
                  '@inline(never) nonisolated private func encoreClear_makeView<V: SwiftUICore::View>(_ view: _GraphValue<V>, _ inputs: _ViewInputs) -> _ViewOutputs { V._makeView(view: view, inputs: inputs) }',
                  '@inline(never) nonisolated private func encoreClear_makeViewList<V: SwiftUICore::View>(_ view: _GraphValue<V>, _ inputs: _ViewListInputs) -> _ViewListOutputs { V._makeViewList(view: view, inputs: inputs) }',
                  '@inline(never) nonisolated private func encoreClear_viewListCount<V: SwiftUICore::View>(_ type: V.Type, _ inputs: _ViewListCountInputs) -> Int? { V._viewListCount(inputs: inputs) }'] * (out != lines)


def generate(module, rounds=80, verbose=True, also=()):
    OUTPUT.mkdir(parents=True, exist_ok=True)
    there = present(module) if module in PARTS else set()
    text = '\n'.join([interface(module), *(interface(other).replace(other + '::', module + '::') for other in also)])
    for other in also:
        text = text.replace(other + '::', module + '::')
    nodes, _ = parse(text.split('\n'))
    imports = [re.sub(r'^(?:@_exported )?(?:public |internal |package )?', '', l.strip()) for l in text.split('\n') if re.match(r'(?:@_exported )?(?:public |internal )?import ', l.strip())]
    imports = [i for i in imports if i.split()[-1] not in (module, *also, '_SwiftConcurrencyShims', '_StringProcessing', 'Swift', '_Concurrency')]
    extra = SHIMS / (module + 'More.swift')
    own = extra.read_text() if extra.exists() else ''
    skip = there | set(re.findall(r'^public (?:final )?(?:struct|class|enum|protocol|actor) (\w+)', own, re.M)) | set(re.findall(r'// inert: without ([\w.]+)', own))
    memo = SHIMS / (module + '.dropped')
    dropped, plain = (set(map(int, l.split())) for l in memo.read_text().split('\n')[:2]) if memo.exists() else (set(), set())
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()
    bare = re.sub(r'\w+::', '', text)
    parents = {m[1]: (m[2] or '').split(',')[0].strip().split('<')[0] for m in re.finditer(r'\bclass (\w+)(?:<[^{]*?>)?(?: : ([^{]*?))?(?: where [^{]*)? \{', bare)}
    classes = set(parents)
    parents = {k: v if v in classes or re.match('NS[A-Z]|UI[A-Z]', v) else '' for k, v in parents.items()}
    empty = {m[1] for m in re.finditer(r'\bclass (\w+)[^\n]*\{\n(?:(?!\n\}).)*?\binit\(\)', text, re.S)}
    examples = {}
    for m in re.finditer(r'^(?:@[\w.]+ )*(?:public struct (\w+)|extension (\w+)) : ([^{\n]*) \{', bare, re.M):
        for protocol in m[3].split(' where ')[0].split(', '):
            if ' where ' not in m[3] and re.search(r'struct %s\b(?!<)' % (m[1] or m[2]), bare):
                examples.setdefault(protocol.strip().split('.')[-1], m[1] or m[2])
    partly = module in PARTS
    if partly:          # our part is a module of its own, next to the system's
        part = 'EncorePart' + module
        made = {n.line and re.search(r'\b(?:struct|class|enum|protocol|actor|typealias)\s+(\w+)', n.line) for n in nodes if n.kind not in ('extension', 'macro')}
        made = {m[1] for m in made if m} - skip
        def ours(nodes):
            for n in nodes:
                n.line = re.sub(r'\b%s::(\w+)' % module, lambda m: (part if m[1] in made else module) + '::' + m[1], n.line)
                if isinstance(n.body, list):
                    n.body = [re.sub(r'\b%s::(\w+)' % module, lambda m: (part if m[1] in made else module) + '::' + m[1], t) for t in n.body]
                ours(n.children or [])
        ours(nodes)
        imports += ['import ' + module, 'import Intents']
    source = OUTPUT / (module + '.swift')
    flow = False                # the compiler finds some mistakes only when it writes code; asked for that when there are no others
    for number in range(rounds):
        writer = Writer(module, skip, dropped, plain)
        writer.classes, writer.shared, writer.parents, writer.empty, writer.examples = classes, set(), parents, empty, examples
        writer.emit('// Written by scripts/inert_module.py from the interface of %s.\nimport Foundation\n%s' % (module, '\n'.join(sorted(set(imports)))), 0)
        writer.emit(PRELUDE, 0)
        writer.write(nodes, 'file')
        for name in sorted(writer.shared):
            writer.emit('nonisolated(unsafe) private let %s_shared = %s(%s)' % (name, name, '' if name in empty else 'encoreInert: ()'), 0)
        writer.out = shown(writer.out)
        source.write_text('\n'.join(writer.out) + '\n')
        found = subprocess.run([*map(str, compiler(part if partly else module, sdk)), *(['-wmo', '-emit-sil', '-o', '/dev/null'] if flow else ['-typecheck']), str(source), *([str(extra)] if own else [])], capture_output=True, text=True).stderr
        errors = [(int(m[1]), m[2]) for m in re.finditer(r'^%s:(\d+):\d+: error: (.*)$' % re.escape(str(source)), found, re.M)]
        if not errors and re.search(r'^error: |fatal error|Stack dump', found, re.M):
            raise SystemExit('%s: the compiler failed:\n%s' % (module, found[:1500]))
        other = [l for l in found.split('\n') if ' error: ' in l and not l.startswith(str(source)) and l[:1] == '/']
        bad = {writer.owner[l] for l, _ in errors} - {0}
        # First what Apple wrote itself gets our empty body, then single members go, and only then whole types.
        again = (bad & writer.bodied) - plain
        members = (bad & writer.leaf) - again
        if verbose:
            print('%s, round %d: %d errors, %d bodies, %d members, %d types%s' % (module, number + 1, len(errors), len(again), len(members), len(bad - writer.leaf), '; ' + other[0][:200] if other else ''), flush=True)
            if number < 1 or not bad and errors or not again and not members:
                seen = {}
                for l, e in errors:
                    seen.setdefault(re.sub(r"'[^']*'", '_', e)[:90], (e[:170], writer.out[l - 1].strip()[:170]))
                for e, line in list(seen.values())[:14]:
                    print('    ', e, '\n         ', line)
        if not errors and flow:
            break
        if not errors:
            flow = True
            continue
        if not bad:
            return None
        if again:
            plain |= again
            dropped |= members if len(members) < 40 else set()
        elif members:
            dropped |= members
        else:
            dropped |= bad
    memo.parent.mkdir(parents=True, exist_ok=True)
    memo.write_text('%s\n%s\n' % (' '.join(map(str, sorted(dropped))), ' '.join(map(str, sorted(plain)))))
    print('%s: %d declarations, %d left out' % (module, writer.number, len(dropped)))
    return source


ALSO = {'AppIntents': ('AppIntentsTypeSupport',)}
PARTS = ('WidgetKit', 'StoreKit', 'VisionKit')          # iOS 15 has these, in an older form: only what is new
YIELD = (*PARTS, 'DeveloperToolsSupport')      # and these step back for what is written by hand (ImageResource, ColorResource)
MODULES = ('_PassKit_SwiftUI', 'FoundationModels', 'ActivityKit', 'AppIntents', 'Charts', 'ExtensionFoundation', '_AppIntents_SwiftUI', '_AppIntents_UIKit', 'WidgetKit', 'StoreKit', 'VisionKit', 'DeveloperToolsSupport', 'DockKit', 'Cinematic')


# iOS 16 lacks these too. DockKit: camera apps ask for a dock as soon as they open, and the call went to address 0 (Blackmagic Camera, issue 37).
NEWER = ('FoundationModels', 'DockKit', 'Cinematic')


def objects(modules=MODULES):
    """All of them compiled, for iOS; scripts/build_missing.py turns the objects into parts of the library."""
    version = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-build-version'], text=True).strip()
    result = []
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], text=True).strip()
    for module in modules:
        result.append(OUTPUT / (module + '.o'))
        extra = SHIMS / (module + 'More.swift')
        digest = hashlib.sha256(version.encode() + Path(__file__).read_bytes() + (extra.read_bytes() if extra.exists() else b'')).hexdigest()
        stamp = OUTPUT / (module + '.stamp')
        if result[-1].exists() and stamp.exists() and stamp.read_text() == digest:
            continue
        source = generate(module, verbose=False, also=ALSO.get(module, ()))
        if not source:
            raise SystemExit(module + ' cannot be written')
        names = ['-Xfrontend', '-module-abi-name', '-Xfrontend', module] if module in PARTS else []
        subprocess.run([*map(str, compiler('EncorePart' + module if module in PARTS else module, sdk)), *names, '-O', '-whole-module-optimization', '-emit-object', str(source), *([str(extra)] if extra.exists() else []),
                        '-o', str(result[-1])], check=True)
        stamp.write_text(digest)
    return result


if __name__ == '__main__':
    for name in sys.argv[1:]:
        generate(name, also=ALSO.get(name, ()))
