import sys
from pathlib import Path
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from database import canonical_schema_casts, schema_digest


class SchemaCanonicalization(unittest.TestCase):
    before = "(ARRAY['a'::character varying, 'b''c'::character varying])::text[]"
    after = "ARRAY[('a'::character varying)::text, ('b''c'::character varying)::text]"

    def test_only_lossless_literal_array_cast_placement_is_equivalent(self):
        self.assertEqual(schema_digest(self.before.encode()), schema_digest(self.after.encode()))
        self.assertNotEqual(schema_digest(self.before.encode()), schema_digest(self.after.replace("'a'", "'changed'").encode()))
        self.assertNotEqual(schema_digest(self.before.encode()), schema_digest(self.before.replace('character varying', 'character varying(1)').encode()))
        self.assertNotEqual(schema_digest(self.before.encode()), schema_digest(self.before.replace('::text[]', '::varchar[]').encode()))
        self.assertNotEqual(schema_digest(self.before.encode()), schema_digest(self.before.replace("'a'", 'NULL').encode()))

    def test_quoted_content_and_function_bodies_are_never_rewritten(self):
        for wrapped in ["'" + self.before.replace("'", "''") + "'", '"' + self.before + '"', '$body$' + self.before + '$body$', '$$' + self.before + '$$', '-- ' + self.before + '\n', '/* ' + self.before + ' */']:
            self.assertEqual(canonical_schema_casts(wrapped), wrapped)
        self.assertNotEqual(schema_digest(('$$' + self.before + '$$').encode()), schema_digest(('$$' + self.after + '$$').encode()))


if __name__ == '__main__':
    unittest.main()
