xquery version "3.1";

(:~
 : Fill in missing @concept-id attributes on tls:ann elements by looking up
 : the annotation's @concept name in the concept definitions.
 :
 : Sources for concept names and ids:
 :   /db/apps/tls-data/concepts
 :   /db/apps/tls-data/domain
 :
 : A name is only used when it resolves to exactly one concept id.  The
 : duplicated-name case (e.g. concept="OBJECT OBJECT") is also resolved when
 : the two halves of the name are identical and the half resolves uniquely.
 :
 : Usage from the eXist REST interface:
 :   Dry run (default, reports only):
 :     GET /exist/apps/tls-app/modules/admin/update-ann-concept-ids.xql
 :   Apply the updates:
 :     GET /exist/apps/tls-app/modules/admin/update-ann-concept-ids.xql?apply=yes
 :
 : The script only adds @concept-id where it is missing; existing values and
 : @concept names are not changed.  Annotation documents are updated in place.
 :)

declare namespace tei = "http://www.tei-c.org/ns/1.0";
declare namespace tls = "http://hxwd.org/ns/1.0";

declare option exist:output-size-limit "10000000";

declare function local:normalize-name($raw as xs:string) as xs:string {
    normalize-space(replace($raw, "_", " "))
};

declare function local:concept-lookup($name-map as map(*), $raw as xs:string) as map(*) {
    let $name := local:normalize-name($raw)
    return
        if ($name = "") then
            map { "reason": "no-concept" }
        else
            let $ids := map:get($name-map, $name)
            return
                if (string-length($ids) > 0 and not(contains($ids, "|"))) then
                    map { "id": $ids, "method": "exact" }
                else if (contains($ids, "|")) then
                    map { "ids": $ids, "reason": "ambiguous" }
                else
                    (: Fallback for names mistakenly duplicated as "NAME NAME" :)
                    let $tokens := tokenize($name, "\s+")
                    let $half := count($tokens) idiv 2
                    let $is-duplicated :=
                        count($tokens) >= 2
                        and (count($tokens) mod 2 = 0)
                        and (every $i in 1 to $half satisfies $tokens[$i] = $tokens[$i + $half])
                    let $candidate :=
                        if ($is-duplicated) then string-join($tokens[1 to $half], " ") else ""
                    let $cids :=
                        if ($candidate ne "" and map:contains($name-map, $candidate))
                        then map:get($name-map, $candidate)
                        else ""
                    return
                        if (string-length($cids) > 0 and not(contains($cids, "|"))) then
                            map { "id": $cids, "method": "duplicated-name" }
                        else if (contains($cids, "|")) then
                            map { "ids": $cids, "reason": "ambiguous-duplicated-name" }
                        else
                            map { "reason": "no-match" }
};

let $apply :=
    try {
        lower-case(request:get-parameter("apply", "no")) = ("yes", "1", "true")
    } catch * {
        false()
    }

(: Build a unique map of normalized concept name -> id.  Ambiguous names are
 : stored as a pipe-delimited list so they can be reported instead of guessed. :)
let $concept-divs :=
    (collection("/db/apps/tls-data/concepts"), collection("/db/apps/tls-data/domain"))
        //tei:div[@type = "concept"][@xml:id]
let $name-map :=
    map:merge(
        for $c in $concept-divs
        group by $name := normalize-space(string(($c/tei:head)[1]))
        where $name ne ""
        return map:entry($name, string-join(distinct-values($c/@xml:id/string()), "|"))
    )

let $missing := collection("/db/apps/tls-data/notes")//tls:ann[not(@concept-id)]
let $names := distinct-values($missing/@concept/string())
let $lookup :=
    map:merge(
        for $n in $names
        return map:entry($n, local:concept-lookup($name-map, $n))
    )

let $resolved :=
    for $ann in $missing
    let $concept := string($ann/@concept)
    let $result := if ($concept = "") then map {} else map:get($lookup, $concept)
    where exists($result) and map:contains($result, "id")
    return map { "ann": $ann, "id": $result?id, "method": $result?method }

let $unresolved :=
    for $ann in $missing
    let $concept := string($ann/@concept)
    let $result := if ($concept = "") then map {} else map:get($lookup, $concept)
    where not(exists($result) and map:contains($result, "id"))
    return map {
        "concept": $concept,
        "reason":
            if ($concept = "") then
                "no-concept"
            else
                ($result?reason, "unknown")[1]
    }

let $exact-count := count(for $r in $resolved where $r?method = "exact" return $r)
let $duplicated-count := count(for $r in $resolved where $r?method = "duplicated-name" return $r)

return
    (
        if ($apply) then
            for $r in $resolved
            return update insert attribute concept-id { $r?id } into $r?ann
        else (),

        <report applied="{$apply}">
            <summary total-missing="{count($missing)}"
                     with-concept="{count($missing[@concept][normalize-space(string(@concept)) ne ''])}"
                     no-concept="{count($missing[not(@concept) or normalize-space(string(@concept)) = ''])}"
                     resolved="{count($resolved)}"
                     exact-match="{$exact-count}"
                     duplicated-name="{$duplicated-count}"
                     unresolved="{count($unresolved)}"/>
            <concept-sources>
                <collection uri="/db/apps/tls-data/concepts" concept-divs="{count(collection('/db/apps/tls-data/concepts')//tei:div[@type='concept'])}"/>
                <collection uri="/db/apps/tls-data/domain" concept-divs="{count(collection('/db/apps/tls-data/domain')//tei:div[@type='concept'])}"/>
            </concept-sources>
            <unresolved>
                {
                    for $u in $unresolved
                    group by $concept := $u?concept, $reason := $u?reason
                    order by $reason, $concept
                    return
                        <entry concept="{$concept}" count="{count($u)}" reason="{$reason}"/>
                }
            </unresolved>
            <usage>{
                if ($apply) then
                    "Updates applied."
                else
                    "Dry run only. Re-run with ?apply=yes to write the updates."
            }</usage>
        </report>
    )
