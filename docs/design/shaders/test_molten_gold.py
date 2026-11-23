"""Reference checks for the shader's left-to-right progress mask."""
from pathlib import Path
import unittest


def reveal(x, width, progress):
    progress = min(1, max(0, progress))
    if progress == 0:
        return 0
    if progress == 1:
        return 1
    remaining = progress * width - x
    t = min(1, max(0, (remaining + 0.6) / 1.2))
    return t * t * (3 - 2 * t)


class ProgressTest(unittest.TestCase):
    def test_horizontal_front(self):
        for width in (76, 620, 1000):
            for progress in (0.25, 0.5, 0.75):
                front = width * progress
                self.assertEqual(reveal(front - 1, width, progress), 1)
                self.assertEqual(reveal(front, width, progress), 0.5)
                self.assertEqual(reveal(front + 1, width, progress), 0)

    def test_empty_full_and_clamping(self):
        for x in (0, 155, 310, 465, 620):
            for progress in (-1, 0):
                self.assertEqual(reveal(x, 620, progress), 0)
            for progress in (1, 2):
                self.assertEqual(reveal(x, 620, progress), 1)

    def test_shader_uses_same_horizontal_mapping(self):
        source = Path(__file__).with_name('molten-gold.glsl').read_text()
        self.assertIn('float remaining = progress * u_resolution.x - gl_FragCoord.x;', source)
        self.assertNotIn('perimeterDistance', source)


if __name__ == '__main__':
    unittest.main()
