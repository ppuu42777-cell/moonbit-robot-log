///|
test "wasm bridge analyzes sample log and populates UTF-8 JSON and Markdown buffers" {
  rlt_reset_rules()
  rlt_load_sample()
  let count = rlt_analyze(30, 60, 3)
  @test.assert_eq(count, 21)
  @test.assert_eq(rlt_get_json_len() > 200, true)
  @test.assert_eq(rlt_get_md_len() > 200, true)
  @test.assert_eq(rlt_get_json_byte(0), '{'.to_int())
}

///|
test "wasm bridge applies custom rules pushed char-by-char" {
  rlt_reset_input()
  rlt_reset_rules()
  for c in "[ERROR] [1797933600.000] [cam]: hikrobot drop\n" {
    rlt_push_input_char(c.to_int())
  }
  for c in "camera: hikrobot\n" {
    rlt_push_rules_char(c.to_int())
  }
  let count = rlt_analyze(30, 60, 3)
  @test.assert_eq(count, 1)
  @test.assert_eq(rlt_get_json_len() > 100, true)
}
