xquery version "3.1";

module namespace pass="http://hxwd.org/lib/passages";

declare namespace tei="http://www.tei-c.org/ns/1.0";

declare variable $pass:div := xs:QName("tei:div");
declare variable $pass:seg := xs:QName("tei:seg");
declare variable $pass:head := xs:QName("tei:head");
declare variable $pass:blocks := ($pass:div, xs:QName("tei:p"), xs:QName("tei:ab"), xs:QName("tei:lg"));
declare variable $pass:characters := (xs:QName("tei:c"), xs:QName("tei:g"), xs:QName("tei:gap"));

declare function pass:label($value as item()?) as xs:string? {
    let $value := normalize-space($value)
    return if (matches($value, "^[1-9][0-9]*(\.[1-9][0-9]*)*$")) then $value else ()
};

declare function pass:content($node as element()) as xs:boolean {
    exists($node/descendant::text()[normalize-space(.)][1]) or
    exists($node/descendant::*[node-name(.) = $pass:characters][1])
};

declare function pass:unit($node as element(), $kind as xs:string, $position as xs:string,
    $number as xs:string?, $parent as map(*)?, $end as element()?) as map(*) {
    let $head := $node/*[node-name(.) = $pass:head][1]
    (: A wildcard walk stays inside the unit. Repeated QName index scans for
     : the first seg are costly in large eXist documents. :)
    let $anchor := if ($kind = "section") then $node/@xml:id/string()
                   else $node/descendant::*[node-name(.) = $pass:seg][@xml:id][1]/@xml:id/string()
    let $id := ($node/@xml:id/string(), $head/@xml:id/string(), $anchor)[1]
    return map {
        "identifier": if ($id) then $kind || ":" || $id else "pos:" || $position,
        "parent": $parent?identifier,
        "level": ($parent?level, 0)[1] + 1,
        "kind": $kind,
        "position": $position,
        "number": $number,
        "title": normalize-space(string($head)),
        "anchor": $anchor,
        "node": $node,
        "end": $end
    }
};

(: Section markers use a dotted number belonging to the enclosing numbered division.
 : Other seg/@n values also encode source IDs and editorial information. :)
declare function pass:walk($node as element(), $unit as map(*)) as map(*)* {
    let $children := $node/*[node-name(.) = $pass:blocks][pass:content(.)]
    let $markers :=
        if (exists($unit?number)) then
            $children[node-name(.) ne $pass:div]/descendant::*[node-name(.) = $pass:seg][@n][
                pass:label(@n) and
                starts-with(@n, $unit?number || ".") and
                not(contains(substring-after(@n, $unit?number || "."), "."))
            ]
        else ()
    for $child at $position in $children
    let $path := $unit?position || "." || $position
    return
        if (node-name($child) = $pass:div) then
            let $number := (pass:label($child/@n), pass:label($child/*[node-name(.) = $pass:head][1]/@n))[1]
            let $division := pass:unit($child, "division", $path, $number, $unit, ())
            return ($division, pass:walk($child, $division))
        else if (exists($markers)) then
            for $marker at $index in $markers[ancestor::*[. is $child]]
            let $next := ($markers[. >> $marker] | $children[node-name(.) = $pass:div][. >> $marker])[1]
            return pass:unit($marker, "section", $path || "." || $index, string($marker/@n), $unit, $next)
        else
            let $number := pass:label($child/@n)
            return pass:unit($child, "block", $path, $number, $unit, ())
};

declare function pass:tree($tei as element(tei:TEI)) as map(*)* {
    let $body := $tei/tei:text/tei:body[1]
    let $divisions := $body/tei:div[pass:content(.)]
    let $units :=
        for $chapter at $position in
            (if (exists($divisions)) then $divisions else $body[pass:content(.)])
        let $number := (pass:label($chapter/@n), pass:label($chapter/*[node-name(.) = $pass:head][1]/@n))[1]
        let $unit := pass:unit($chapter, "division", string($position), $number, (), ())
        return ($unit, pass:walk($chapter, $unit))
    let $counts := map:merge(
        for $unit in $units
        group by $id := $unit?identifier
        return map:entry($id, count($unit))
    )
    return
        for $unit in $units
        let $id := $unit?identifier
        let $parent := $unit?parent
        let $parent-position := replace($unit?position,
            if ($unit?kind = "section") then "\.[^.]+\.[^.]+$" else "\.[^.]+$", "")
        return map:merge(($unit, map {
            "identifier": if ($counts($id) gt 1) then "pos:" || $unit?position else $id,
            "parent": if ($parent and $counts($parent) gt 1) then "pos:" || $parent-position else $parent
        }), map {"duplicates": "use-last"})
};

declare function pass:resolve($units as map(*)*, $ref as xs:string) as map(*)* {
    let $ids := $units[?identifier = $ref]
    let $encoded := $units[?number = $ref]
    return
        if (exists($ids)) then $ids
        else if (exists($encoded)) then $encoded
        else
            let $parts := tokenize($ref, "\.")
            let $has-numbered-chapters := exists($units[?level = 1][exists(?number)])
            let $chapters := $units[?level = 1][
                ?number = $parts[1] or (not($has-numbered-chapters) and ?position = $parts[1])
            ]
            return
                if (count($parts) = 1) then $chapters
                else if (count($parts) = 2) then
                    for $chapter in $chapters
                    let $children := $units[?parent = $chapter?identifier]
                    return
                        if (exists($children[exists(?number)])) then $children[?number = $parts[2]]
                        else $children[?position = ($chapter?position || "." || $parts[2])]
                else ()
};

declare function pass:last($unit as map(*)) as node() {
    let $node := $unit?node
    return
        if ($unit?kind = "section") then
            let $scope := $node/ancestor::tei:div[1]
            let $scope := ($scope, $node/ancestor::tei:body[1])[1]
            return
                if (exists($unit?end)) then ($scope//node()[not(node())][. << $unit?end])[last()]
                else (($scope//node())[last()], $node)[1]
        else ($node/descendant-or-self::node())[last()]
};

(: Copy the smallest TEI subtree containing the interval, keeping ancestors
 : of both boundary nodes and preserving attributes and inline markup. :)
declare function pass:slice($node as node(), $start as node(), $end as node()) as node()? {
    if ($node >> $end) then ()
    else if ($node << $start and empty($start/ancestor::node()[. is $node])) then ()
    else if ($node instance of element() and
        (exists($start/ancestor::node()[. is $node]) or exists($end/ancestor::node()[. is $node]))) then
        element {node-name($node)} {
            $node/@*,
            $node/node() ! pass:slice(., $start, $end)
        }
    else $node
};

declare function pass:fragment($tei as element(tei:TEI), $first as map(*), $last as map(*)) as element(tei:TEI) {
    element {node-name($tei)} {
        $tei/@*,
        $tei/tei:teiHeader,
        element {QName("https://w3id.org/api/dts#", "dts:wrapper")} {
            pass:slice($tei/tei:text/tei:body[1], $first?node, pass:last($last))
        }
    }
};
