///|
test "wasm bridge analyzes sample log and populates UTF-8 JSON, Markdown, and CSV" {
  rlt_reset_rules()
  rlt_reset_filter()
  rlt_load_sample()
  let count = rlt_analyze(30, 60, 3)
  @test.assert_eq(count, 21)
  @test.assert_eq(rlt_get_json_len() > 200, true)
  @test.assert_eq(rlt_get_md_len() > 200, true)
  @test.assert_eq(rlt_get_csv_len() > 100, true)
  @test.assert_eq(rlt_get_svg_len() > 500, true)
  @test.assert_eq(rlt_get_json_byte(0), '{'.to_int())
  @test.assert_eq(rlt_get_csv_byte(0), 'l'.to_int())
  @test.assert_eq(rlt_get_svg_byte(0), '<'.to_int())
  @test.assert_eq(rlt_get_md_byte(0), '#'.to_int())
  @test.assert_eq(rlt_get_csv_byte(-1), 0)
  @test.assert_eq(rlt_get_svg_byte(-1), 0)
}

///|
test "wasm bridge presets and version regression compare work end-to-end" {
  rlt_reset_rules()
  rlt_reset_filter()
  rlt_load_preset(1)
  @test.assert_eq(rlt_analyze(30, 60, 3), 12)
  rlt_load_preset(2)
  @test.assert_eq(rlt_analyze(30, 60, 3), 9)
  rlt_load_preset(3)
  @test.assert_eq(rlt_analyze(30, 60, 3), 6)

  rlt_load_compare_sample()
  @test.assert_eq(rlt_get_compare_base_len() > 50, true)
  @test.assert_eq(rlt_get_compare_cand_len() > 50, true)
  @test.assert_eq(rlt_get_compare_base_byte(0), '['.to_int())
  @test.assert_eq(rlt_get_compare_cand_byte(0), '['.to_int())
  @test.assert_eq(rlt_compare(30, 60, 3), 1)
  @test.assert_eq(rlt_get_json_len() > 100, true)
  @test.assert_eq(rlt_get_md_len() > 100, true)

  rlt_reset_compare()
  for c in "[INFO] [1797933600.000] [n]: ok\n" {
    rlt_push_compare_base_char(c.to_int())
    rlt_push_compare_cand_char(c.to_int())
  }
  @test.assert_eq(rlt_compare(30, 60, 3), 0)
}

///|
test "wasm bridge supports multi-file isolation, custom rules, and live filters" {
  rlt_reset_input()
  rlt_reset_rules()
  rlt_reset_filter()
  for c in "[ERROR] [1797933600.000] [cam]: hikrobot drop\n" {
    rlt_push_input_char(c.to_int())
  }
  rlt_commit_input_file()
  for
    c in "unparsed banner in file 2\n[WARN] [1797933605.000] [lidar]: lidar timeout\n" {
    rlt_push_input_char(c.to_int())
  }
  for c in "camera: hikrobot\n" {
    rlt_push_rules_char(c.to_int())
  }
  for c in "cam" {
    rlt_push_filter_node_char(c.to_int())
  }
  for c in "camera" {
    rlt_push_filter_cat_char(c.to_int())
  }
  rlt_set_filter_min_level(3)
  let count = rlt_analyze(30, 60, 3)
  @test.assert_eq(count, 1)
  @test.assert_eq(rlt_get_json_len() > 100, true)
  rlt_reset_filter()
}
