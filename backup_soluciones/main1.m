%% ================================================================
%  MAIN — Simulador (FAO-56 + HYDRUS, 1 día)
%  ================================================================
clear; clc; close all;

fprintf('\n========================================\n');
fprintf('SIMULADOR DE RIEGO - FAO-56 + HYDRUS\n');
fprintf('========================================\n\n');

%% [1] Configuración global
fprintf('[1] Configurando simulación...\n');

conf = cfg.config("sevilla", "lechuga", 4, "manual");

% Crear ID único y estructura de carpetas
run_id = datestr(now, 'yyyymmdd_HHMMSS');
run_dir = fullfile(conf.paths.root_dir, "results", run_id);

% Crear carpetas
if ~exist(run_dir, 'dir')
    mkdir(run_dir);
end
mkdir(fullfile(run_dir, 'config_used'));
mkdir(fullfile(run_dir, 'hydrus_work'));
mkdir(fullfile(run_dir, 'plots'));

fprintf('   ✓ ID: %s\n', run_id);
fprintf('   ✓ Carpeta: %s\n', run_dir);

%% [2] Clima recortado al ciclo del cultivo
fprintf('\n[2] Cargando datos climáticos...\n');

cl = clima.load_timeseries(conf);

% Número de días del ciclo (usar serie diaria)
n_days = height(cl.daily);

fprintf('   ✓ Periodo: %s → %s\n', ...
    datestr(cl.daily.Time(1)), datestr(cl.daily.Time(end)));
fprintf('   ✓ Duración: %d días\n', n_days);

%% [3] θ_FC y θ_WP con van Genuchten
fprintf('\n[3] Calculando parámetros hidráulicos...\n');

[conf.fao.theta_fc, conf.fao.theta_wp] = fao.theta_fc_wp_from_vg( ...
    conf.soil, ...
    conf.fao.h_theta_fc_value, conf.fao.h_theta_fc_unit, ...
    conf.fao.h_theta_wp_value, conf.fao.h_theta_wp_unit);

fprintf('   θ_FC = %.3f | θ_WP = %.3f\n', conf.fao.theta_fc, conf.fao.theta_wp);

% REW/TEW con Ze de config
Eev = fao.evap_layer_params(conf.fao.theta_fc, conf.fao.theta_wp, conf.fao.Ze_m, "table");
conf.fao.REW_mm = Eev.REW_mm;
conf.fao.TEW_mm = Eev.TEW_mm;

fprintf('   REW = %.2f mm | TEW = %.2f mm\n', conf.fao.REW_mm, conf.fao.TEW_mm);

%% [4] Zr(t) [cm] y diario
fprintf('\n[4] Calculando profundidad de raíces...\n');

% Zr_cm: serie en la base temporal de cl.t (horaria o diaria)
% Zr_day_cm: serie diaria (longitud n_days)
[Zr_cm, Zr_day_cm] = fao.root_depth(conf, cl.t);

% Para referencia: convertir a metros y re-muestrear si hace falta
Zr_m = Zr_cm / 100;
Zr_dTB = timetable(cl.t(:), Zr_m(:), 'VariableNames', {'Zr_m'});
if conf.sim.timebase == "hour"
    Zr_dTB = retime(Zr_dTB, 'daily', 'mean');
end

fprintf('   Zr inicial = %.1f cm\n', Zr_cm(1));
fprintf('   Zr máximo  = %.1f cm\n', max(Zr_cm));

%% [5] Kcb(t) y Kcmax
fprintf('\n[5] Calculando coeficientes de cultivo...\n');

[Kcb_step, Kcb_tab_day, Kcb_day, Kcmax_day, h_day, metaK] = fao.kcb_curve(conf, cl);

fprintf('   Kcb_tab (medio) = %.2f\n', mean(Kcb_tab_day, 'omitnan'));
fprintf('   Kcb_adj (medio) = %.2f\n', mean(Kcb_day, 'omitnan'));
fprintf('   Kcmax   (medio) = %.2f\n', mean(Kcmax_day, 'omitnan'));
fprintf('   h_med           = %.2f m\n', mean(h_day, 'omitnan'));

%% [6] Copiar template HYDRUS
fprintf('\n[6] Copiando template HYDRUS...\n');

template_dir = fullfile(conf.paths.root_dir, conf.paths.ref_rel);

copyfile(fullfile(template_dir, "SELECTOR.IN"),   fullfile(run_dir, "hydrus_work"));
copyfile(fullfile(template_dir, 'PROFILE.DAT'),   fullfile(run_dir, 'hydrus_work'));
copyfile(fullfile(template_dir, 'ATMOSPH.IN'),    fullfile(run_dir, 'hydrus_work'));
copyfile(fullfile(template_dir, 'HYDRUS1D.DAT'),  fullfile(run_dir, 'hydrus_work'));
copyfile(fullfile(template_dir, 'METEO.IN'),      fullfile(run_dir, 'hydrus_work'));

%% [7] Guardar configuración usada
fprintf('\n[7] Guardando configuración...\n');

config_file = fullfile(run_dir, 'config_used', 'config_completa.mat');
save(config_file, 'conf', 'Eev', 'cl', 'run_id', 'run_dir', ...
     'Kcb_step', 'Kcb_day', 'Kcmax_day', 'h_day', 'Zr_cm', 'Zr_day_cm', 'metaK');
fprintf('   ✓ Guardado en: config_used/config_completa.mat\n');

% Crear README
utils.readme(run_dir, run_id, conf, n_days);

%% [8] Gráficos de validación
fprintf('\n[8] Generando gráficos...\n');

% Figura 1: Coeficientes y raíces
fig1 = figure('Position', [100, 100, 1200, 800]);

subplot(3,1,1);
plot(cl.t, Kcb_step, 'b-', 'LineWidth', 1.5); hold on;
plot(metaK.t_daily, Kcmax_day, 'r--', 'LineWidth', 1);
ylabel('Coeficiente [-]');
title(sprintf('Coeficientes - %s', conf.cultivo.nombre));
legend('Kcb ajustado', 'Kcmax');
grid on;

subplot(3,1,2);
plot(cl.t, Zr_cm, 'g-', 'LineWidth', 1.5);
ylabel('Profundidad [cm]');
title('Profundidad de raíces (perfil temporal)');
set(gca, 'YDir', 'reverse');  % opcional, para ver profundidad hacia abajo
grid on;

subplot(3,1,3);
plot(metaK.t_daily, h_day*100, 'm-', 'LineWidth', 1.5);
ylabel('Altura [cm]');
xlabel('Fecha');
title('Altura del cultivo');
grid on;

saveas(fig1, fullfile(run_dir, 'plots', 'parametros_cultivo.png'));
fprintf('   ✓ parametros_cultivo.png\n');

% Figura 2: Clima diario
fig2 = figure('Position', [150, 150, 1200, 600]);

subplot(2,1,1);
plot(cl.daily.Time, cl.daily.ET0_mm, 'b-', 'LineWidth', 1);
ylabel('ET_0 [mm/d]');
title('Datos climáticos diarios');
grid on;

subplot(2,1,2);
if ismember('Prec_mm', cl.daily.Properties.VariableNames)
    Pplot = cl.daily.Prec_mm;
else
    % fallback: usar cl.P si existe
    if isfield(cl,'P')
        Pplot = cl.P(1:height(cl.daily));
    else
        Pplot = zeros(height(cl.daily),1);
    end
end
plot(cl.daily.Time, Pplot, 'k-', 'LineWidth', 1);
ylabel('Precipitación [mm/d]');
xlabel('Fecha');
grid on;

saveas(fig2, fullfile(run_dir, 'plots', 'clima.png'));
fprintf('   ✓ clima.png\n');

%% ========================================================================
% [9] CONFIGURAR Y EJECUTAR HYDRUS PARA 1 DÍA
% ========================================================================
fprintf('\n[9] Configurando y preparando HYDRUS (1 día)...\n');

% Estructura de resultados (pensada para futuro bucle diario)
results = struct();
results.run_id = run_id;
results.conf   = conf;
results.start_date = cl.daily.Time(1);
results.end_date   = cl.daily.Time(end);
results.daily = struct([]);   % se irán añadiendo entradas por día

% Directorio de trabajo de HYDRUS
dir_run = fullfile(run_dir, "hydrus_work");

% -------------------------------------------------------------------------
% 9.1 Escribir SELECTOR.IN desde la configuración
% -------------------------------------------------------------------------
dir_selector = fullfile(dir_run, "SELECTOR.IN");
hydrus.write_SELECTOR_IN(conf, dir_selector);
fprintf('   ✓ SELECTOR.IN generado\n');

% -------------------------------------------------------------------------
% 9.2 Escribir PROFILE.DAT (estado inicial)
%      Por ahora: perfil inicial por defecto (h = -100 cm, conc. de C.profile_dat)
%      En el futuro: leer Profile.out del día anterior y pasar h_init_cm.
% -------------------------------------------------------------------------
dir_profile = fullfile(dir_run, 'PROFILE.DAT');
hydrus.write_PROFILE_DAT(conf, dir_profile);
fprintf('   ✓ PROFILE.DAT generado (estado inicial por defecto)\n');

% -------------------------------------------------------------------------
% 9.3 Escribir ATMOSPH.IN para el día k = 1 usando FAO-56 (dual Kc)
% -------------------------------------------------------------------------
k = 1;                      % día de cultivo (1 = primer día)
Dr_prev_mm = 0.0;           % agotamiento inicial en zona radicular [mm]
De_prev_mm = 0.0;           % agotamiento inicial en capa superficial [mm]
Ie_mm      = 0.0;           % riego efectivo [mm] (0 para esta prueba)

Kcb_k      = Kcb_day(k);
Kcmax_k    = Kcmax_day(k);
Zr_k_cm    = Zr_day_cm(k);

dir_atmosph = fullfile(dir_run, 'ATMOSPH.IN');

[Dr_next_mm, De_next_mm, daily] = hydrus.write_ATMOSPH_IN( ...
    conf, cl, k, Dr_prev_mm, De_prev_mm, ...
    Kcb_k, Kcmax_k, Zr_k_cm, Ie_mm, dir_atmosph);

fprintf('   ✓ ATMOSPH.IN generado para el día %d\n', k);
fprintf('     Dr_next = %.2f mm | De_next = %.2f mm\n', Dr_next_mm, De_next_mm);

% -------------------------------------------------------------------------
% 9.4 Ejecutar HYDRUS-1D (a implementar en run_hydrus.m)
% -------------------------------------------------------------------------
fprintf('\n   [PENDIENTE] Ejecutar HYDRUS-1D con run_hydrus...\n');
[ok, status, info_run] = hydrus.run_hydrus(dir_run, conf);
fprintf('   HYDRUS ok = %d, status = %d\n', ok, status);
if ~ok
    disp('   Detalles posibles de error (info_run.error_lines):');
    disp(info_run.error_lines);
end

fprintf('\n>>> FIN MAIN (configuración y preparación completadas)\n');

%% [10] Leer salidas HYDRUS y registrar resultados del día k
fprintf('\n[10] Leyendo salidas de HYDRUS y registrando resultados...\n');

plots_dir = fullfile(run_dir, 'plots');

% Índice del día en la estructura (pensando en bucle futuro)
day_idx = numel(results.daily) + 1;

% --- Metadatos diarios (FAO-56 + HYDRUS) ---
results.daily(day_idx).k        = k;
results.daily(day_idx).date     = cl.daily.Time(k);
results.daily(day_idx).Dr_prev  = Dr_prev_mm;
results.daily(day_idx).De_prev  = De_prev_mm;
results.daily(day_idx).Dr_next  = Dr_next_mm;
results.daily(day_idx).De_next  = De_next_mm;
results.daily(day_idx).Kcb      = Kcb_k;
results.daily(day_idx).Kcmax    = Kcmax_k;
results.daily(day_idx).Zr_cm    = Zr_k_cm;
results.daily(day_idx).Ie_mm    = Ie_mm;
results.daily(day_idx).ok       = ok;
results.daily(day_idx).status   = status;

% --- Leer Profile.out ---
prof = hydrus.read_Profile_out(fullfile(run_dir,'hydrus_work','Profile.out'));
results.daily(day_idx).prof = prof;

% --- Gráfico del perfil de propiedades del suelo (Profile.out) ---
fig_prof = figure('Position',[200,200,1000,500]);
tiledlayout(1,2);

nexttile;
plot(prof.THs, prof.z, '-o', 'LineWidth', 1.5);
set(gca, 'YDir','reverse');
xlabel('\theta_s [-]');
ylabel('Profundidad z [cm]');
title('Contenido de agua a saturación (\theta_s)');
grid on;

nexttile;
plot(prof.Ks, prof.z, '-o', 'LineWidth', 1.5);
set(gca, 'YDir','reverse');
xlabel('K_s [L/T]');
ylabel('Profundidad z [cm]');
title('Conductividad hidráulica saturada (K_s)');
grid on;

sgtitle(sprintf('Perfil hidráulico inicial - Día k = %d', k));
saveas(fig_prof, fullfile(plots_dir, sprintf('profile_day_%03d.png', k)));
fprintf('   ✓ profile_day_%03d.png\n', k);

% --- Leer Nod_Inf.out ---
nod = hydrus.read_Nod_Inf(fullfile(run_dir,'hydrus_work','Nod_Inf.out'));
results.daily(day_idx).nod = nod;

z   = nod.z;            % [Nn x 1]
t   = nod.t;            % [Nt x 1]
theta = nod.theta;      % [Nn x Nt]
c1  = nod.conc(:,:,1);  % [Nn x Nt], soluto 1

%% Figura: perfiles de concentración en dos instantes
fig_c = figure('Position',[250,250,800,600]); hold on;
plot(c1(:,1),   z, '-k', 'LineWidth',1.2, 'DisplayName', sprintf('t = %.2f d', t(1)));
plot(c1(:,end), z, '-r', 'LineWidth',1.2, 'DisplayName', sprintf('t = %.2f d', t(end)));
set(gca, 'YDir', 'reverse');
xlabel('Concentración [M/L^3]');
ylabel('Profundidad z [cm]');
title(sprintf('Perfiles de concentración - Día k = %d', k));
legend('Location','best');
grid on;

saveas(fig_c, fullfile(plots_dir, sprintf('conc_profiles_day_%03d.png', k)));
fprintf('   ✓ conc_profiles_day_%03d.png\n', k);

%% escribir prfile.dat para la siguiente iteración
nod = hydrus.read_Nod_Inf(fullfile(dir_run, 'Nod_Inf.out'));

[theta_init, conc_init] = hydrus_state_from_NodInf(nod);

% Reescribir PROFILE.DAT para el siguiente día
write_PROFILE_DAT(conf, fullfile(dir_run, 'PROFILE.DAT'), theta_init, conc_init);

%% Figura: evolución temporal de \theta en nodos seleccionados
nodos_graf  = [11 21 31 41 51 61 71 81 91 101];
nodos_graf  = nodos_graf(nodos_graf <= numel(z));  % por si el perfil es más corto

fig_theta = figure('Position',[300,300,900,600]); hold on;
for i = 1:length(nodos_graf)
    plot(t, theta(nodos_graf(i),:), '-*', 'LineWidth', 1.0, ...
        'DisplayName', sprintf('Nodo %d (z = %.1f cm)', ...
                               nodos_graf(i), z(nodos_graf(i))));
end
xlabel('Tiempo [d]');
ylabel('\theta [-]');
title(sprintf('Evolución de \\theta en nodos seleccionados - Día k = %d', k));
legend('Location','best');
grid on;

saveas(fig_theta, fullfile(plots_dir, sprintf('theta_time_day_%03d.png', k)));
fprintf('   ✓ theta_time_day_%03d.png\n', k);

%% Guardar resultados en un .mat
results_file = fullfile(run_dir, 'results_day.mat');
save(results_file, 'results');
fprintf('   ✓ Resultados guardados en %s\n', results_file);

fprintf('\n>>> FIN MAIN (configuración, HYDRUS y post-proceso del día %d)\n', k);