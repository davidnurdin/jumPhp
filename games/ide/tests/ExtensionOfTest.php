<?php

namespace Tests;

use App\Main;
use PHPUnit\Framework\TestCase;

final class ExtensionOfTest extends TestCase
{
    private function project(array $extensions, string $clean = ''): string
    {
        $dir = sys_get_temp_dir() . '/jph-extof-' . bin2hex(random_bytes(4));
        mkdir("$dir/tools", 0775, true);
        file_put_contents("$dir/tools/project-clean.list", $clean);
        foreach ($extensions as $id) {
            mkdir("$dir/extensions/$id", 0775, true);
            file_put_contents("$dir/extensions/$id/composer.json", json_encode(['name' => "jumphp/$id", 'type' => 'jumphp-extension']));
        }
        return $dir;
    }

    private function extensionOf(string $root): ?array
    {
        $m = new \ReflectionMethod(Main::class, 'extensionOf');
        return $m->invoke((new \ReflectionClass(Main::class))->newInstanceWithoutConstructor(), $root);
    }

    public function testJumphpsOwnExtensionsCopiedWithTheFrameworkDoNotMakeAProjectAnExtension(): void
    {
        // an older project: the template copied JumPHP's own extensions; it is a graphic app, it must get Publish and the jumphp.net import
        $root = $this->project(['particles', 'physics', 'collision', 'tiles'], "rm extensions/particles\nrm extensions/physics\n");
        self::assertNull($this->extensionOf($root));
        exec('rm -rf ' . escapeshellarg($root));
    }

    public function testAnExtensionOfTheUsersOwnStillMakesItAnExtensionProject(): void
    {
        $root = $this->project(['particles', 'my-fx']);
        $found = $this->extensionOf($root);
        self::assertSame('my-fx', $found['id'] ?? null);
        exec('rm -rf ' . escapeshellarg($root));
    }
}
