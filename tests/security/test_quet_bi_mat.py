import unittest

from quet_bi_mat import scan_line


class SecretScannerRegressionTest(unittest.TestCase):
    def test_ignores_saved_secret_function_indirection(self):
        self.assertEqual(scan_line("$password = Read-SavedSecret $PasswordFile"), [])
        self.assertEqual(scan_line("$env:PGPASSWORD = Read-SavedSecret $PasswordFile"), [])

    def test_ignores_token_status_properties(self):
        line = "return { missing_token_status: 401, missing_token: denied, }"
        self.assertEqual(scan_line(line), [])

    def test_detects_literal_secret_and_pgpassword(self):
        literal = "literal-" + "secret-value"
        self.assertEqual(len(scan_line("password = '" + literal + "'")), 1)
        self.assertEqual(len(scan_line("$env:PGPASSWORD = '" + literal + "'")), 1)


if __name__ == "__main__":
    unittest.main()
