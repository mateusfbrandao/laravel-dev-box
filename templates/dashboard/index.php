<?php
$userHome = posix_getpwuid(posix_getuid())['dir'];
$configDir = $userHome . '/.config/devbox';
$pathsConfigFile = $configDir . '/paths.conf';
$projectsDir = $userHome . '/Projetos';
if (file_exists($pathsConfigFile)) {
    $config = parse_ini_file($pathsConfigFile);
    if (isset($config['PROJECTS_DIR'])) {
        $projectsDir = $config['PROJECTS_DIR'];
    }
}
$versions = [];
$versionsConfigFile = $configDir . '/versions.conf';
if (file_exists($versionsConfigFile)) {
    $versions = parse_ini_file($versionsConfigFile);
}
$dbName = strtolower($versions['DB_NAME'] ?? '');
$phpMyAdminInstalled = file_exists('/usr/share/phpmyadmin/index.php');
$pgAdminInstalled = strpos($dbName, 'postgres') !== false;
$mailpitInstalled = file_exists('/usr/local/bin/mailpit');
$projects = [];
$projectsListFile = $configDir . '/projects.list';
if (file_exists($projectsListFile)) {
    $projectNames = file($projectsListFile, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES);
    foreach ($projectNames as $name) {
        $path = $projectsDir . '/' . $name;
        if (is_dir($path) && file_exists($path . '/artisan')) {
            $laravelVersion = 'N/A';
            if (file_exists($path . '/composer.json')) {
                $composerJson = json_decode(file_get_contents($path . '/composer.json'), true);
                if (isset($composerJson['require']['laravel/framework'])) {
                    $laravelVersion = $composerJson['require']['laravel/framework'];
                }
            }
            $domainSlug = strtolower(preg_replace('/[^a-zA-Z0-9]/', '', $name));
            $projects[] = ['name' => $name, 'url' => "https://{$domainSlug}.test", 'laravelVersion' => $laravelVersion];
        }
    }
}
?>
<!DOCTYPE html>
<html lang="pt-br">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Dashboard</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; background: #f8f9fa; color: #343a40; max-width: 800px; margin: 2rem auto; padding: 2rem; border-radius: .5rem; box-shadow: 0 0 10px rgba(0,0,0,.05); }
        h1 { color: #0d6efd; }
        h2 { color: #343a40; border-bottom: 1px solid #dee2e6; padding-bottom: .5rem; margin-top: 2rem; }
        ul { list-style: none; padding: 0; }
        li { background: white; border: 1px solid #dee2e6; padding: 1rem; margin-bottom: 1rem; border-radius: .3rem; display: flex; justify-content: space-between; align-items: center; }
        a { text-decoration: none; font-weight: bold; color: #0d6efd; }
        a:hover { text-decoration: underline; }
    </style>
</head>
<body>
    <h1>🚀 Dashboard Laravel Dev Box</h1>
    <h2>Links Rápidos</h2>
    <p>
        <?php if ($phpMyAdminInstalled): ?>
            <a href="http://pma.test" target="_blank">phpMyAdmin</a> |
        <?php endif; ?>
        <?php if ($pgAdminInstalled): ?>
            <a href="http://<?php echo htmlspecialchars($_SERVER['SERVER_ADDR'] ?? '127.0.0.1'); ?>/pgadmin4" target="_blank">pgAdmin4</a> |
        <?php endif; ?>
        <?php if ($mailpitInstalled): ?>
            <a href="http://localhost:8025" target="_blank">Mailpit</a> |
        <?php endif; ?>
        <a href="https://projetos.test/phpinfo.php" target="_blank">PHP info</a>
    </p>
    <h2>Versões do Ambiente</h2>
    <p>
        PHP: <?php echo htmlspecialchars($versions['PHP_VERSION_INSTALLED'] ?? 'N/A'); ?> |
        NGINX: <?php echo htmlspecialchars($versions['NGINX_VERSION'] ?? 'N/A'); ?> |
        <?php echo htmlspecialchars($versions['DB_NAME'] ?? 'Banco de Dados'); ?>: <?php echo htmlspecialchars($versions['DB_VERSION'] ?? 'N/A'); ?>
    </p>
    <h2>Projetos</h2>
    <ul>
        <?php if (empty($projects)): ?>
            <li>Nenhum projeto encontrado. Use <code>laravel-new</code> para criar um.</li>
        <?php else: foreach ($projects as $p): ?>
            <li>
                <div>
                    <a href="<?=$p["url"]?>" target="_blank"><?=$p["name"]?></a><br>
                    <small>Laravel: <?php echo htmlspecialchars($p['laravelVersion']); ?></small>
                </div>
                <span><?=$p["url"]?></span>
            </li>
        <?php endforeach; endif; ?>
    </ul>
</body>
</html>
