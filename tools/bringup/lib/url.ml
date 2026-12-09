let decode_percent text =
  let hex = function
    | '0'..'9' as c -> Char.code c - Char.code '0'
    | 'a'..'f' as c -> Char.code c - Char.code 'a' + 10
    | 'A'..'F' as c -> Char.code c - Char.code 'A' + 10
    | _ -> -1 in
  let buffer = Buffer.create (String.length text) in
  let rec loop index =
    if index >= String.length text then Buffer.contents buffer
    else if text.[index] = '%' && index + 2 < String.length text then
      let high = hex text.[index + 1] and low = hex text.[index + 2] in
      if high >= 0 && low >= 0 then begin
        Buffer.add_char buffer (Char.chr (high * 16 + low));
        loop (index + 3)
      end else begin Buffer.add_char buffer text.[index]; loop (index + 1) end
    else begin Buffer.add_char buffer text.[index]; loop (index + 1) end
  in
  loop 0

let is_external url =
  List.exists (fun prefix -> String.starts_with ~prefix url)
    ["http:"; "https:"; "mailto:"; "javascript:"; "data:"; "//"; "tel:"]

(* A link that resolves inside the manual tree: not external and not
   absolute. *)
let is_local url =
  url <> "" && not (is_external url) && not (String.starts_with ~prefix:"/" url)

(* [split url] is the file part of [url] without its query string, and the
   raw (still percent-encoded) fragment, if any. *)
let split url =
  let file, fragment = match String.index_opt url '#' with
    | None -> url, None
    | Some i -> String.sub url 0 i, Some (String.sub url (i + 1) (String.length url - i - 1)) in
  let file = match String.index_opt file '?' with
    | None -> file
    | Some i -> String.sub file 0 i in
  file, fragment
