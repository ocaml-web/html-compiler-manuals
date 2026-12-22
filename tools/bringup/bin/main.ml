let ( // ) = Filename.concat

open Bringup_lib

let rec find_repo_root directory =
  let marker = Version_config.reference_version // "manual.css" in
  if Sys.file_exists (directory // marker) then directory
  else
    let parent = Filename.dirname directory in
    if parent = directory then failwith ("cannot find repository root (expected " ^ marker ^ ")")
    else find_repo_root parent

let extract_git_version root ref_name version =
  let temp = Filename.get_temp_dir_name () // Printf.sprintf "bringup-%d-%s" (Unix.getpid ()) version in
  Fs.remove_tree temp;
  Fs.mkdir_p temp;
  try
    let archive = temp // "source.tar" in
    let input = Unix.open_process_args_in "git"
        [|"git"; "-C"; root; "archive"; ref_name; version|] in
    let output = open_out_bin archive in
    let status =
      try
        Fs.copy_channel input output;
        close_out output;
        Unix.close_process_in input
      with exn ->
        close_in_noerr input;
        close_out_noerr output;
        raise exn in
    (match status with
     | Unix.WEXITED 0 -> ()
     | _ -> failwith ("git archive failed for " ^ ref_name ^ "/" ^ version));
    let pid = Unix.create_process "tar" [|"tar"; "-xf"; archive; "-C"; temp|]
        Unix.stdin Unix.stdout Unix.stderr in
    let _, tar_status = Unix.waitpid [] pid in
    (match tar_status with Unix.WEXITED 0 -> () | _ -> failwith "failed to extract git archive");
    temp, temp // version
  with exn -> Fs.remove_tree temp; raise exn

let run ~version ~src ~dst ~reference_root ~verify_dir ~from_git ~in_place =
  try
    match verify_dir with
    | Some directory ->
        if version <> None || src <> None || dst <> None || reference_root <> None ||
           from_git <> None || in_place then
          failwith "--verify cannot be combined with build options";
        let errors = Verify.verify directory in
        if errors = [] then print_endline ("Verification passed: " ^ directory)
        else begin
          List.iter prerr_endline errors;
          failwith ("verification failed with " ^ string_of_int (List.length errors) ^ " issue(s)")
        end
    | None ->
        let version = match version with
          | Some version -> version
          | None -> failwith "--version is required unless --verify is used" in
        let root = find_repo_root (Sys.getcwd ()) in
        if from_git <> None && src <> None then
          failwith "--src cannot be combined with --from-git, which reads the source from Git";
        if in_place && from_git = None then
          failwith "--in-place requires --from-git so the build reads a clean source snapshot";
        if in_place && dst <> None then failwith "--dst cannot be combined with --in-place";
        let version_root = root // version in
        let temp_root, source = match from_git with
          | Some ref_name -> let temp, source = extract_git_version root ref_name version in Some temp, source
          | None -> None, Option.value ~default:version_root src in
        Fun.protect
          ~finally:(fun () -> Option.iter Fs.remove_tree temp_root)
          (fun () ->
            let destination =
              if in_place then version_root
              else Option.value ~default:(root // "_bringup_out" // version) dst in
            let reference_root = Option.value ~default:root reference_root in
            let output = Pipeline.run ~version ~src:source ~dst:destination ~reference_root in
            print_endline ("Built and verified " ^ output))
  with
  | Failure message -> prerr_endline ("bringup: " ^ message); exit 1
  | Invalid_argument message -> prerr_endline ("bringup: " ^ message); exit 1
  | exn ->
      prerr_endline ("bringup: " ^ Printexc.to_string exn);
      Printexc.print_backtrace stderr;
      exit 1

let version_arg =
  let open Cmdliner in
  Arg.(value & opt (some string) None & info ["version"; "v"] ~docv:"VERSION" ~doc:"Manual version, from 3.07 through 4.11.")

let src_arg =
  let open Cmdliner in
  Arg.(value & opt (some dir) None & info ["src"] ~docv:"DIR" ~doc:"Raw source manual directory.")

let dst_arg =
  let open Cmdliner in
  Arg.(value & opt (some string) None & info ["dst"] ~docv:"DIR" ~doc:"Destination directory (default: _bringup_out/VERSION).")

let reference_arg =
  let open Cmdliner in
  Arg.(value & opt (some dir) None & info ["reference-root"] ~docv:"DIR" ~doc:("Repository root containing the " ^ Bringup_lib.Version_config.reference_version ^ " reference assets (default: found from the current directory)."))

let verify_arg =
  let open Cmdliner in
  Arg.(value & opt (some dir) None & info ["verify"] ~docv:"DIR" ~doc:"Verify an already generated manual tree.")

let from_git_arg =
  let open Cmdliner in
  Arg.(value & opt (some string) None & info ["from-git"] ~docv:"REF" ~doc:"Read a clean version snapshot from this Git ref.")

let in_place_arg =
  let open Cmdliner in
  Arg.(value & flag & info ["in-place"] ~doc:"Replace VERSION after verifying a --from-git build.")

let term =
  let open Cmdliner in
  Term.(const (fun version src dst reference_root verify_dir from_git in_place ->
      run ~version ~src ~dst ~reference_root ~verify_dir ~from_git ~in_place)
    $ version_arg $ src_arg $ dst_arg $ reference_arg $ verify_arg $ from_git_arg $ in_place_arg)

let () =
  let open Cmdliner in
  Printexc.record_backtrace true;
  let command = Cmd.v (Cmd.info "bringup" ~doc:"Upgrade a legacy OCaml manual to the current HTML layout.") term in
  exit (Cmd.eval command)
