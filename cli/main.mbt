// The `typst` command: the command line interface of typst.mbt (upstream
// `typst-cli/src/main.rs`), in `internal/cli`.

///|
async fn main {
  @platform.exit(@typst_cli.run())
}
