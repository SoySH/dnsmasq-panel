#!/bin/bash

set -e

echo "[+] Instalando dependencias..."
sudo apt update
sudo apt install -y dnsmasq nginx php php-fpm

echo "[+] Deteniendo y deshabilitando systemd-resolved..."
sudo systemctl disable systemd-resolved
sudo systemctl stop systemd-resolved

echo "[+] Configurando /etc/resolv.conf para usar 127.0.0.1 (dnsmasq)..."
sudo rm -f /etc/resolv.conf
echo "nameserver 127.0.0.1" | sudo tee /etc/resolv.conf

echo "[+] Agregando nameserver externo a /etc/dnsmasq.conf..."
echo "server=8.8.8.8" | sudo tee -a /etc/dnsmasq.conf

echo "[+] Creando archivo custom-dns.conf..."
sudo mkdir -p /etc/dnsmasq.d
echo "# Registros personalizados" | sudo tee /etc/dnsmasq.d/custom-dns.conf

echo "[+] Habilitando dnsmasq..."
sudo systemctl enable dnsmasq
sudo systemctl restart dnsmasq

# Detectar IP local del servidor
SERVER_IP=$(hostname -I | awk '{print $1}')
echo "[+] IP detectada del servidor: $SERVER_IP"

echo "[+] Creando panel web en /var/www/html/dns-panel..."
sudo mkdir -p /var/www/html/dns-panel

# index.html
cat <<EOF | sudo tee /var/www/html/dns-panel/index.html > /dev/null
<!DOCTYPE html>
<html lang="es">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Panel DNS Local</title>
  <link rel="stylesheet" href="styles.css">
  <link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
</head>
<body>
  <div class="container">
    <header>
      <h1><i class="fas fa-network-wired"></i> Panel DNS Local</h1>
      <p>Gestiona tus registros DNS personalizados</p>
    </header>

    <div class="card">
      <div class="card-header">
        <h2><i class="fas fa-plus-circle"></i> Agregar nuevo registro DNS</h2>
      </div>
      <div class="card-body">
        <form id="dnsForm">
          <div class="form-group">
            <label for="ip">Dirección IP:</label>
            <input type="text" id="ip" placeholder="Ej: 192.168.1.10" required>
          </div>
          <div class="form-group">
            <label for="dominio">Nombre de dominio:</label>
            <input type="text" id="dominio" placeholder="Ej: servidor.local" required>
          </div>
          <div class="form-actions">
            <button type="submit" class="btn btn-primary">
              <i class="fas fa-save"></i> Guardar
            </button>
            <button type="reset" class="btn btn-secondary">
              <i class="fas fa-undo"></i> Limpiar
            </button>
          </div>
        </form>
      </div>
    </div>

    <div class="card mt-4">
      <div class="card-header">
        <h2><i class="fas fa-list"></i> Registros DNS existentes</h2>
        <button id="refreshBtn" class="btn btn-refresh">
          <i class="fas fa-sync-alt"></i>
        </button>
      </div>
      <div class="card-body">
        <div class="table-responsive">
          <table id="dnsTable">
            <thead>
              <tr>
                <th>Dominio</th>
                <th>IP</th>
                <th>Acciones</th>
              </tr>
            </thead>
            <tbody id="dnsEntries">
              <tr class="loading-row">
                <td colspan="3">Cargando registros...</td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </div>

    <!-- Modal para editar -->
    <div id="editModal" class="modal">
      <div class="modal-content">
        <div class="modal-header">
          <h2>Editar registro DNS</h2>
          <span class="close">&times;</span>
        </div>
        <div class="modal-body">
          <form id="editForm">
            <input type="hidden" id="editOriginalDomain">
            <div class="form-group">
              <label for="editIp">Dirección IP:</label>
              <input type="text" id="editIp" required>
            </div>
            <div class="form-group">
              <label for="editDominio">Nombre de dominio:</label>
              <input type="text" id="editDominio" required>
            </div>
            <div class="form-actions">
              <button type="submit" class="btn btn-primary">
                <i class="fas fa-save"></i> Actualizar
              </button>
              <button type="button" class="btn btn-secondary" id="cancelEdit">
                <i class="fas fa-times"></i> Cancelar
              </button>
            </div>
          </form>
        </div>
      </div>
    </div>

    <!-- Notificación -->
    <div id="notification" class="notification">
      <span id="notificationMessage"></span>
      <span class="notification-close">&times;</span>
    </div>
  </div>

  <footer>
    <p>Panel DNS Local &copy; <span id="currentYear"></span></p>
  </footer>

  <script src="script.js"></script>
</body>
</html>
EOF

# add.php
cat <<'EOF' | sudo tee /var/www/html/dns-panel/add.php > /dev/null
<?php
if ($_SERVER["REQUEST_METHOD"] == "POST") {
    $ip = $_POST["ip"];
    $dominio = $_POST["dominio"];

    // Validar datos
    if (filter_var($ip, FILTER_VALIDATE_IP) && preg_match('/^[a-zA-Z0-9.-]+$/', $dominio)) {
        // Escapar para uso en shell
        $ip = escapeshellarg($ip);
        $dominio = escapeshellarg($dominio);

        // Ejecutar script de actualización
        $output = shell_exec("sudo /var/www/html/dns-panel/update.sh add $ip $dominio");
        echo "Registro agregado: $dominio -> $ip";
    } else {
        http_response_code(400);
        echo "Datos inválidos";
    }
}
?>
EOF

# delete.php
cat <<'EOF' | sudo tee /var/www/html/dns-panel/delete.php > /dev/null
<?php
if ($_SERVER["REQUEST_METHOD"] == "POST") {
    $domain = $_POST["domain"];

    // Validar datos
    if (preg_match('/^[a-zA-Z0-9.-]+$/', $domain)) {
        // Escapar para uso en shell
        $domain = escapeshellarg($domain);

        // Ejecutar script de eliminación
        $output = shell_exec("sudo /var/www/html/dns-panel/update.sh delete $domain");
        echo "Registro eliminado: $domain";
    } else {
        http_response_code(400);
        echo "Dominio inválido";
    }
}
?>
EOF

# script.js
cat <<'EOF' | sudo tee /var/www/html/dns-panel/script.js > /dev/null
document.addEventListener('DOMContentLoaded', function() {
  // Elementos DOM
  const dnsForm = document.getElementById('dnsForm');
  const dnsTable = document.getElementById('dnsTable');
  const dnsEntries = document.getElementById('dnsEntries');
  const refreshBtn = document.getElementById('refreshBtn');
  const editModal = document.getElementById('editModal');
  const editForm = document.getElementById('editForm');
  const closeModal = document.querySelector('.close');
  const cancelEdit = document.getElementById('cancelEdit');
  const notification = document.getElementById('notification');
  const notificationMessage = document.getElementById('notificationMessage');
  const notificationClose = document.querySelector('.notification-close');

  // Establecer año actual en el footer
  document.getElementById('currentYear').textContent = new Date().getFullYear();

  // Cargar registros DNS al iniciar
  loadDnsEntries();

  // Event Listeners
  dnsForm.addEventListener('submit', addDnsEntry);
  refreshBtn.addEventListener('click', loadDnsEntries);
  editForm.addEventListener('submit', updateDnsEntry);
  closeModal.addEventListener('click', closeEditModal);
  cancelEdit.addEventListener('click', closeEditModal);
  notificationClose.addEventListener('click', hideNotification);

  // Funciones
  function loadDnsEntries() {
    // Mostrar indicador de carga
    dnsEntries.innerHTML = '<tr class="loading-row"><td colspan="3">Cargando registros...</td></tr>';

    // Animación del botón de actualizar
    refreshBtn.classList.add('rotating');

    fetch('get-entries.php')
      .then(response => response.json())
      .then(data => {
        refreshBtn.classList.remove('rotating');

        if (data.length === 0) {
          dnsEntries.innerHTML = '<tr class="empty-row"><td colspan="3">No hay registros DNS. Agrega uno nuevo.</td></tr>';
          return;
        }

        dnsEntries.innerHTML = '';
        data.forEach(entry => {
          const row = document.createElement('tr');
          row.innerHTML = `
            <td>${entry.domain}</td>
            <td>${entry.ip}</td>
            <td class="action-buttons">
              <button class="btn btn-success btn-sm edit-btn" data-domain="${entry.domain}" data-ip="${entry.ip}">
                <i class="fas fa-edit"></i> Editar
              </button>
              <button class="btn btn-danger btn-sm delete-btn" data-domain="${entry.domain}">
                <i class="fas fa-trash"></i> Eliminar
              </button>
            </td>
          `;
          dnsEntries.appendChild(row);
        });

        // Agregar event listeners a los botones de editar y eliminar
        document.querySelectorAll('.edit-btn').forEach(btn => {
          btn.addEventListener('click', openEditModal);
        });

        document.querySelectorAll('.delete-btn').forEach(btn => {
          btn.addEventListener('click', deleteDnsEntry);
        });
      })
      .catch(error => {
        refreshBtn.classList.remove('rotating');
        dnsEntries.innerHTML = '<tr class="empty-row"><td colspan="3">Error al cargar registros. Intenta de nuevo.</td></tr>';
        showNotification('Error al cargar los registros DNS', true);
        console.error('Error:', error);
      });
  }

  function addDnsEntry(e) {
    e.preventDefault();

    const ip = document.getElementById('ip').value.trim();
    const dominio = document.getElementById('dominio').value.trim();

    if (!validateIp(ip) || !validateDomain(dominio)) {
      showNotification('IP o dominio inválido', true);
      return;
    }

    const formData = new FormData();
    formData.append('ip', ip);
    formData.append('dominio', dominio);

    fetch('add.php', {
      method: 'POST',
      body: formData
    })
    .then(response => response.text())
    .then(data => {
      showNotification('Registro DNS agregado correctamente');
      dnsForm.reset();
      loadDnsEntries();
    })
    .catch(error => {
      showNotification('Error al agregar el registro DNS', true);
      console.error('Error:', error);
    });
  }

  function openEditModal() {
    const domain = this.getAttribute('data-domain');
    const ip = this.getAttribute('data-ip');

    document.getElementById('editOriginalDomain').value = domain;
    document.getElementById('editDominio').value = domain;
    document.getElementById('editIp').value = ip;

    editModal.style.display = 'block';
  }

  function closeEditModal() {
    editModal.style.display = 'none';
  }

  function updateDnsEntry(e) {
    e.preventDefault();

    const originalDomain = document.getElementById('editOriginalDomain').value;
    const newDomain = document.getElementById('editDominio').value.trim();
    const newIp = document.getElementById('editIp').value.trim();

    if (!validateIp(newIp) || !validateDomain(newDomain)) {
      showNotification('IP o dominio inválido', true);
      return;
    }

    const formData = new FormData();
    formData.append('originalDomain', originalDomain);
    formData.append('newDomain', newDomain);
    formData.append('newIp', newIp);

    fetch('update.php', {
      method: 'POST',
      body: formData
    })
    .then(response => response.text())
    .then(data => {
      closeEditModal();
      showNotification('Registro DNS actualizado correctamente');
      loadDnsEntries();
    })
    .catch(error => {
      showNotification('Error al actualizar el registro DNS', true);
      console.error('Error:', error);
    });
  }

  function deleteDnsEntry() {
    if (!confirm('¿Estás seguro de que deseas eliminar este registro DNS?')) {
      return;
    }

    const domain = this.getAttribute('data-domain');

    const formData = new FormData();
    formData.append('domain', domain);

    fetch('delete.php', {
      method: 'POST',
      body: formData
    })
    .then(response => response.text())
    .then(data => {
      showNotification('Registro DNS eliminado correctamente');
      loadDnsEntries();
    })
    .catch(error => {
      showNotification('Error al eliminar el registro DNS', true);
      console.error('Error:', error);
    });
  }

  function showNotification(message, isError = false) {
    notificationMessage.textContent = message;
    notification.className = isError ? 'notification error' : 'notification';
    notification.style.display = 'block';

    // Ocultar automáticamente después de 5 segundos
    setTimeout(hideNotification, 5000);
  }

  function hideNotification() {
    notification.style.display = 'none';
  }

  function validateIp(ip) {
    // Validación básica de IP
    const ipPattern = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/;
    if (!ipPattern.test(ip)) return false;

    const parts = ip.split('.');
    for (let part of parts) {
      const num = parseInt(part, 10);
      if (num < 0 || num > 255) return false;
    }

    return true;
  }

  function validateDomain(domain) {
    // Validación básica de dominio
    return /^[a-zA-Z0-9.-]+$/.test(domain);
  }
});
EOF

# get-entries.php
cat <<'EOF' | sudo tee /var/www/html/dns-panel/get-entries.php > /dev/null
<?php
// Archivo para obtener los registros DNS existentes
$configFile = '/etc/dnsmasq.d/custom-dns.conf';
$entries = [];

if (file_exists($configFile)) {
    $lines = file($configFile, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES);

    foreach ($lines as $line) {
        // Ignorar líneas de comentarios
        if (strpos($line, '#') === 0) {
            continue;
        }

        // Extraer dominio e IP de la línea
        if (preg_match('/address=\/([^\/]+)\/([0-9.]+)/', $line, $matches)) {
            $entries[] = [
                'domain' => $matches[1],
                'ip' => $matches[2]
            ];
        }
    }
}

// Devolver como JSON
header('Content-Type: application/json');
echo json_encode($entries);
?>
EOF

# styles.css
cat <<'EOF' | sudo tee /var/www/html/dns-panel/styles.css > /dev/null
:root {
  --primary-color: #4a6fa5;
  --primary-dark: #3a5a8c;
  --secondary-color: #6c757d;
  --success-color: #28a745;
  --danger-color: #dc3545;
  --warning-color: #ffc107;
  --light-color: #f8f9fa;
  --dark-color: #343a40;
  --body-bg: #f5f7fa;
  --card-bg: #ffffff;
  --border-color: #dee2e6;
  --shadow: 0 4px 6px rgba(0, 0, 0, 0.1);
  --border-radius: 8px;
  --transition: all 0.3s ease;
}

* {
  margin: 0;
  padding: 0;
  box-sizing: border-box;
}

body {
  font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif;
  background-color: var(--body-bg);
  color: var(--dark-color);
  line-height: 1.6;
  padding-bottom: 60px;
}

.container {
  max-width: 1200px;
  margin: 0 auto;
  padding: 20px;
}

header {
  text-align: center;
  margin-bottom: 30px;
  padding: 20px 0;
}

header h1 {
  color: var(--primary-color);
  margin-bottom: 10px;
}

header p {
  color: var(--secondary-color);
}

.card {
  background-color: var(--card-bg);
  border-radius: var(--border-radius);
  box-shadow: var(--shadow);
  overflow: hidden;
  margin-bottom: 20px;
}

.card-header {
  background-color: var(--primary-color);
  color: white;
  padding: 15px 20px;
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.card-header h2 {
  font-size: 1.25rem;
  margin: 0;
}

.card-body {
  padding: 20px;
}

.form-group {
  margin-bottom: 15px;
}

.form-group label {
  display: block;
  margin-bottom: 5px;
  font-weight: 500;
}

input[type="text"] {
  width: 100%;
  padding: 10px 15px;
  border: 1px solid var(--border-color);
  border-radius: 4px;
  font-size: 16px;
  transition: var(--transition);
}

input[type="text"]:focus {
  outline: none;
  border-color: var(--primary-color);
  box-shadow: 0 0 0 3px rgba(74, 111, 165, 0.25);
}

.form-actions {
  display: flex;
  gap: 10px;
  margin-top: 20px;
}

.btn {
  padding: 10px 20px;
  border: none;
  border-radius: 4px;
  cursor: pointer;
  font-size: 16px;
  font-weight: 500;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  transition: var(--transition);
}

.btn i {
  font-size: 14px;
}

.btn-primary {
  background-color: var(--primary-color);
  color: white;
}

.btn-primary:hover {
  background-color: var(--primary-dark);
}

.btn-secondary {
  background-color: var(--secondary-color);
  color: white;
}

.btn-secondary:hover {
  background-color: #5a6268;
}

.btn-success {
  background-color: var(--success-color);
  color: white;
}

.btn-success:hover {
  background-color: #218838;
}

.btn-danger {
  background-color: var(--danger-color);
  color: white;
}

.btn-danger:hover {
  background-color: #c82333;
}

.btn-refresh {
  background-color: var(--primary-color);
  color: white;
  padding: 8px;
  border-radius: 50%;
  width: 36px;
  height: 36px;
}

.btn-refresh:hover {
  background-color: var(--primary-dark);
  transform: rotate(180deg);
}

.btn-sm {
  padding: 5px 10px;
  font-size: 14px;
}

.table-responsive {
  overflow-x: auto;
}

table {
  width: 100%;
  border-collapse: collapse;
}

table th, table td {
  padding: 12px 15px;
  text-align: left;
  border-bottom: 1px solid var(--border-color);
}

table th {
  background-color: #f8f9fa;
  font-weight: 600;
}

table tbody tr:hover {
  background-color: rgba(0, 0, 0, 0.02);
}

.action-buttons {
  display: flex;
  gap: 5px;
}

.loading-row td {
  text-align: center;
  padding: 20px;
  color: var(--secondary-color);
}

.empty-row td {
  text-align: center;
  padding: 20px;
  color: var(--secondary-color);
}

/* Modal */
.modal {
  display: none;
  position: fixed;
  z-index: 1000;
  left: 0;
  top: 0;
  width: 100%;
  height: 100%;
  background-color: rgba(0, 0, 0, 0.5);
  overflow: auto;
}

.modal-content {
  background-color: var(--card-bg);
  margin: 10% auto;
  border-radius: var(--border-radius);
  box-shadow: var(--shadow);
  width: 90%;
  max-width: 500px;
  animation: modalopen 0.3s;
}

@keyframes modalopen {
  from {opacity: 0; transform: translateY(-20px);}
  to {opacity: 1; transform: translateY(0);}
}

.modal-header {
  background-color: var(--primary-color);
  color: white;
  padding: 15px 20px;
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.modal-header h2 {
  font-size: 1.25rem;
  margin: 0;
}

.close {
  color: white;
  font-size: 28px;
  font-weight: bold;
  cursor: pointer;
}

.modal-body {
  padding: 20px;
}

/* Notification */
.notification {
  position: fixed;
  bottom: 20px;
  right: 20px;
  background-color: var(--success-color);
  color: white;
  padding: 15px 20px;
  border-radius: var(--border-radius);
  box-shadow: var(--shadow);
  display: none;
  z-index: 1001;
  animation: slideIn 0.3s;
}

@keyframes slideIn {
  from {transform: translateX(100%);}
  to {transform: translateX(0);}
}

.notification.error {
  background-color: var(--danger-color);
}

.notification-close {
  margin-left: 15px;
  font-weight: bold;
  cursor: pointer;
}

/* Footer */
footer {
  text-align: center;
  padding: 20px;
  background-color: var(--primary-color);
  color: white;
  position: fixed;
  bottom: 0;
  width: 100%;
}

/* Responsive */
@media (max-width: 768px) {
  .form-actions {
    flex-direction: column;
  }

  .btn {
    width: 100%;
  }

  .action-buttons {
    flex-direction: column;
    gap: 5px;
  }

  .action-buttons .btn {
    width: 100%;
  }

  .modal-content {
    margin: 20% auto;
    width: 95%;
  }
}

.mt-4 {
  margin-top: 20px;
}

/* Animación para el botón de actualizar */
@keyframes rotating {
  from {
    transform: rotate(0deg);
  }
  to {
    transform: rotate(360deg);
  }
}

.rotating {
  animation: rotating 1s linear infinite;
}
EOF

# update.php
cat <<'EOF' | sudo tee /var/www/html/dns-panel/update.php > /dev/null
<?php
if ($_SERVER["REQUEST_METHOD"] == "POST") {
    $originalDomain = $_POST["originalDomain"];
    $newDomain = $_POST["newDomain"];
    $newIp = $_POST["newIp"];

    // Validar datos
    if (filter_var($newIp, FILTER_VALIDATE_IP) && preg_match('/^[a-zA-Z0-9.-]+$/', $newDomain)) {
        // Escapar para uso en shell
        $originalDomain = escapeshellarg($originalDomain);
        $newDomain = escapeshellarg($newDomain);
        $newIp = escapeshellarg($newIp);

        // Ejecutar script de actualización
        $output = shell_exec("sudo /var/www/html/dns-panel/update.sh update $originalDomain $newDomain $newIp");
        echo "Registro actualizado: $newDomain -> $newIp";
    } else {
        http_response_code(400);
        echo "Datos inválidos";
    }
}
?>
EOF

# update.sh
cat <<'EOF' | sudo tee /var/www/html/dns-panel/update.sh > /dev/null
#!/bin/bash
# Script para gestionar registros DNS en dnsmasq

action=$1
conf="/etc/dnsmasq.d/custom-dns.conf"

case "$action" in
  "add")
    ip=$2
    dominio=$3
    linea="address=/$dominio/$ip"

    if ! grep -q "$dominio" "$conf"; then
      echo "$linea" | sudo tee -a "$conf"
    else
      sudo sed -i "s|.*$dominio.*|$linea|" "$conf"
    fi
    ;;

  "update")
    originalDomain=$2
    newDomain=$3
    newIp=$4

    # Eliminar comillas simples que vienen de escapeshellarg en PHP
    originalDomain=${originalDomain//\'/}
    newDomain=${newDomain//\'/}
    newIp=${newIp//\'/}

    # Crear la nueva línea
    newLine="address=/$newDomain/$newIp"

    # Buscar y reemplazar la línea existente
    sudo sed -i "s|address=/$originalDomain/.*|$newLine|" "$conf"
    ;;

  "delete")
    domain=$2

    # Eliminar comillas simples que vienen de escapeshellarg en PHP
    domain=${domain//\'/}

    # Eliminar la línea que contiene el dominio
    sudo sed -i "/address=\/$domain\//d" "$conf"
    ;;

  *)
    echo "Acción no válida"
    exit 1
    ;;
esac

# Reiniciar dnsmasq para aplicar cambios
sudo systemctl restart dnsmasq
EOF

# Permisos y sudoers
sudo chmod +x /var/www/html/dns-panel/update.sh
echo "www-data ALL=(ALL) NOPASSWD: /var/www/html/dns-panel/update.sh" | sudo tee /etc/sudoers.d/dns-panel

echo "[+] Configurando Nginx..."
sudo tee /etc/nginx/sites-available/dns-panel > /dev/null <<EOF
server {
    listen 80;
    server_name _;

    root /var/www/html/dns-panel;
    index index.html index.php;

    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php-fpm.sock;
    }

    location / {
        try_files \$uri \$uri/ =404;
    }
}
EOF

sudo ln -s /etc/nginx/sites-available/dns-panel /etc/nginx/sites-enabled/dns-panel || true
sudo rm -f /etc/nginx/sites-enabled/default
sudo systemctl restart nginx

echo "[✓] Panel DNS listo en: http://$SERVER_IP/"