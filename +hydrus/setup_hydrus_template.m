function setup_hydrus_template(C)
% SETUP_HYDRUS_TEMPLATE: Crea y configura template de HYDRUS-1D
%
% Este script:
%   1. Genera configuración HYDRUS con Feddes + solutos
%   2. Crea archivos base en carpeta template
%   3. Valida la configuración
%
% Uso:
%   load('configuraciones.mat', 'C');
%   setup_hydrus_template(C);

fprintf('\n========================================\n');
fprintf('CONFIGURANDO TEMPLATE HYDRUS-1D\n');
fprintf('========================================\n\n');

%% 1. GENERAR CONFIGURACIÓN BASE
fprintf('1. Generando configuración...\n');
hydrus_cfg = hydrus.generate_hydrus_template(C);

%% 2. AJUSTES ESPECÍFICOS PARA TU CULTIVO (LECHUGA)
fprintf('2. Ajustando parámetros para lechuga...\n');

% Parámetros Feddes ajustados para lechuga
hydrus_cfg.Feddes.P0 = -10;       % Sin anoxia hasta -10 cm
hydrus_cfg.Feddes.POpt = -33;     % Óptimo en CC (≈-33 cm)
hydrus_cfg.Feddes.P2H = -300;     % Alta demanda hasta -300 cm
hydrus_cfg.Feddes.P2L = -800;     % Baja demanda hasta -800 cm
hydrus_cfg.Feddes.P3 = -8000;     % Marchitez a -8000 cm (≈800 kPa)
hydrus_cfg.Feddes.r2H = 0.5;      % Demanda alta > 0.5 cm/d
hydrus_cfg.Feddes.r2L = 0.1;      % Demanda baja < 0.1 cm/d

% Profundidad máxima de raíces para lechuga
hydrus_cfg.Zr_init = C.cultivo.Zr_min * 100;  % m → cm (5 cm inicial)

% Condición inicial: suelo en capacidad de campo
h_FC_cm = -33;  % Capacidad de campo típica
soil = hydrus_cfg.soil;
h_abs = abs(h_FC_cm);
Se = 1 / (1 + (soil.alpha * h_abs)^soil.n)^(1 - 1/soil.n);
theta_FC = soil.thr + Se * (soil.ths - soil.thr);

hydrus_cfg.h_init = ones(hydrus_cfg.NumNP, 1) * h_FC_cm;
hydrus_cfg.theta_init = ones(hydrus_cfg.NumNP, 1) * theta_FC;

fprintf('   θ inicial = %.3f (h = %.0f cm, CC)\n', theta_FC, h_FC_cm);

%% 3. CREAR CARPETA TEMPLATE
fprintf('3. Creando carpeta template...\n');
template_dir = fullfile(C.paths.root_dir, 'ref_templates', 'h1d_configured');

if exist(template_dir, 'dir')
    fprintf('   ⚠ Carpeta existente, se sobrescribirá\n');
    rmdir(template_dir, 's');
end

mkdir(template_dir);
fprintf('   ✓ Carpeta creada: %s\n', template_dir);

%% 4. ESCRIBIR ARCHIVOS BASE
fprintf('4. Escribiendo archivos HYDRUS...\n');

% SELECTOR.IN
hydrus.write_SELECTOR_IN(hydrus_cfg, template_dir);

% PROFILE.DAT
hydrus.write_PROFILE_DAT(hydrus_cfg, template_dir);

% ATMOSPH.IN (plantilla vacía para 1 día)
atmosph_template = struct();
atmosph_template.tAtm = [0; 1];
atmosph_template.Prec = [0; 0];
atmosph_template.rSoil = [0; 0];
atmosph_template.rRoot = [0; 0];
atmosph_template.hCritA = hydrus_cfg.hCritA;
atmosph_template.cTop = [0.001, 0.0001, 0.005];  % Concentraciones bajas iniciales
hydrus.write_ATMOSPH_IN(atmosph_template, template_dir);

% ROOTDIST.IN (distribución inicial)
root_data = struct();
root_data.z_nodes = hydrus_cfg.z_nodes;
root_data.Zr = hydrus_cfg.Zr_init;
hydrus.write_ROOTDIST_IN(root_data, template_dir);

%% 5. GUARDAR CONFIGURACIÓN
fprintf('5. Guardando configuración...\n');
save(fullfile(template_dir, 'hydrus_config.mat'), 'hydrus_cfg');
fprintf('   ✓ hydrus_config.mat guardado\n');

%% 6. CREAR ARCHIVO README
fprintf('6. Creando documentación...\n');
readme_path = fullfile(template_dir, 'README.txt');
fid = fopen(readme_path, 'w');
fprintf(fid, '===========================================\n');
fprintf(fid, 'TEMPLATE HYDRUS-1D CONFIGURADO\n');
fprintf(fid, '===========================================\n\n');
fprintf(fid, 'Fecha creación: %s\n', datestr(now));
fprintf(fid, 'Cultivo: %s\n', C.cultivo.nombre);
fprintf(fid, 'Ubicación: %s\n\n', C.cultivo.ubicacion);

fprintf(fid, 'CONFIGURACIÓN:\n');
fprintf(fid, '--------------\n');
fprintf(fid, 'Dominio: %.0f cm, %d nodos\n', ...
        abs(hydrus_cfg.ProfileDepth), hydrus_cfg.NumNP);
fprintf(fid, 'Modelo: van Genuchten-Mualem\n');
fprintf(fid, '  θr = %.3f\n', soil.thr);
fprintf(fid, '  θs = %.3f\n', soil.ths);
fprintf(fid, '  α  = %.4f cm⁻¹\n', soil.alpha);
fprintf(fid, '  n  = %.3f\n', soil.n);
fprintf(fid, '  Ks = %.2f cm/d\n\n', soil.Ks);

fprintf(fid, 'ROOT WATER UPTAKE (Feddes):\n');
fprintf(fid, '---------------------------\n');
fprintf(fid, '  P0    = %6.0f cm (anoxia)\n', hydrus_cfg.Feddes.P0);
fprintf(fid, '  POpt  = %6.0f cm (óptimo)\n', hydrus_cfg.Feddes.POpt);
fprintf(fid, '  P2H   = %6.0f cm (alta demanda)\n', hydrus_cfg.Feddes.P2H);
fprintf(fid, '  P2L   = %6.0f cm (baja demanda)\n', hydrus_cfg.Feddes.P2L);
fprintf(fid, '  P3    = %6.0f cm (marchitez)\n', hydrus_cfg.Feddes.P3);
fprintf(fid, '  r2H   = %.3f cm/d\n', hydrus_cfg.Feddes.r2H);
fprintf(fid, '  r2L   = %.3f cm/d\n\n', hydrus_cfg.Feddes.r2L);

fprintf(fid, 'SOLUTOS:\n');
fprintf(fid, '--------\n');
fprintf(fid, '  1. NH4+ (amonio)\n');
fprintf(fid, '  2. NO2- (nitrito)\n');
fprintf(fid, '  3. NO3- (nitrato)\n\n');

fprintf(fid, 'CONDICIÓN INICIAL:\n');
fprintf(fid, '------------------\n');
fprintf(fid, '  h     = %.0f cm (capacidad de campo)\n', h_FC_cm);
fprintf(fid, '  θ     = %.3f\n', theta_FC);
fprintf(fid, '  Zr    = %.1f cm (inicial)\n\n', hydrus_cfg.Zr_init);

fprintf(fid, 'ARCHIVOS:\n');
fprintf(fid, '---------\n');
fprintf(fid, '  SELECTOR.IN  - Configuración principal\n');
fprintf(fid, '  PROFILE.DAT  - Perfil inicial (θ, h, C)\n');
fprintf(fid, '  ATMOSPH.IN   - Condiciones atmosféricas (template)\n');
fprintf(fid, '  ROOTDIST.IN  - Distribución de raíces\n\n');

fprintf(fid, 'USO EN SIMULADOR:\n');
fprintf(fid, '----------------\n');
fprintf(fid, '  1. Copiar esta carpeta a workspace de simulación\n');
fprintf(fid, '  2. Actualizar ATMOSPH.IN con datos del día\n');
fprintf(fid, '  3. Actualizar PROFILE.DAT con salidas paso anterior\n');
fprintf(fid, '  4. Ejecutar HYDRUS (1 día)\n');
fprintf(fid, '  5. Leer salidas (NOD_INF, BALANCE)\n');
fprintf(fid, '  6. Repetir para siguiente día\n');

fclose(fid);
fprintf('   ✓ README.txt creado\n');

%% 7. VALIDACIÓN FINAL
fprintf('\n7. Validación final...\n');
files_required = {'SELECTOR.IN', 'PROFILE.DAT', 'ATMOSPH.IN', 'ROOTDIST.IN'};
all_ok = true;
for i = 1:length(files_required)
    fpath = fullfile(template_dir, files_required{i});
    if exist(fpath, 'file')
        fprintf('   ✓ %s\n', files_required{i});
    else
        fprintf('   ✗ FALTA: %s\n', files_required{i});
        all_ok = false;
    end
end

%% 8. RESUMEN
fprintf('\n========================================\n');
if all_ok
    fprintf('✓ TEMPLATE CONFIGURADO EXITOSAMENTE\n');
else
    fprintf('✗ ERRORES EN CONFIGURACIÓN\n');
end
fprintf('========================================\n\n');

fprintf('Carpeta template: %s\n', template_dir);
fprintf('Archivos creados: %d\n', length(files_required) + 2);
fprintf('\nPróximos pasos:\n');
fprintf('  1. Revisar README.txt en la carpeta template\n');
fprintf('  2. (Opcional) Ajustar parámetros Feddes si necesario\n');
fprintf('  3. Usar hydrus.copy_template() en cada iteración\n');
fprintf('  4. Ejecutar simulación día a día\n\n');

end