%% ================================================================
%  MAIN_DAILY_LOOP — Simulador día a día (FAO-56 + HYDRUS)
%  ================================================================
%  
%  Este script ejecuta HYDRUS-1D de forma iterativa, día por día:
%    1. Día k: ejecuta HYDRUS con clima y condiciones del día
%    2. Lee salidas finales (θ, h, concentraciones)
%    3. Las usa como condiciones iniciales del día k+1
%    4. Repite hasta completar todo el ciclo del cultivo
%
%  Autor: [Tu nombre]
%  Fecha: [Fecha]
%  ================================================================

clear; clc; close all;

fprintf('\n========================================\n');
fprintf('SIMULADOR DE RIEGO - BUCLE DIARIO\n');
fprintf('FAO-56 + HYDRUS (día a día)\n');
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
mkdir(fullfile(run_dir, 'daily_outputs'));  % Para guardar outputs día a día

fprintf('   ✓ ID: %s\n', run_id);
fprintf('   ✓ Carpeta: %s\n', run_dir);

%% [2] Clima recortado al ciclo del cultivo
fprintf('\n[2] Cargando datos climáticos...\n');

cl = clima.load_timeseries(conf);

% Número de días del ciclo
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

[Zr_cm, Zr_day_cm] = fao.root_depth(conf, cl.t);
Zr_m = Zr_cm / 100;

fprintf('   Zr inicial = %.1f cm\n', Zr_cm(1));
fprintf('   Zr máximo  = %.1f cm\n', max(Zr_cm));

%% [5] Kcb(t) y Kcmax
fprintf('\n[5] Calculando coeficientes de cultivo...\n');

[Kcb_step, Kcb_tab_day, Kcb_day, Kcmax_day, h_day, metaK] = fao.kcb_curve(conf, cl);

fprintf('   Kcb_tab (medio) = %.2f\n', mean(Kcb_tab_day, 'omitnan'));
fprintf('   Kcb_adj (medio) = %.2f\n', mean(Kcb_day, 'omitnan'));
fprintf('   Kcmax   (medio) = %.2f\n', mean(Kcmax_day, 'omitnan'));

%% [6] Copiar template HYDRUS inicial
fprintf('\n[6] Copiando template HYDRUS...\n');

template_dir = fullfile(conf.paths.root_dir, conf.paths.ref_rel);
hydrus_work = fullfile(run_dir, 'hydrus_work');

% Copiar archivos estáticos (SELECTOR.IN, HYDRUS1D.DAT, METEO.IN)
copyfile(fullfile(template_dir, 'HYDRUS1D.DAT'), hydrus_work);
if exist(fullfile(template_dir, 'METEO.IN'), 'file')
    copyfile(fullfile(template_dir, 'METEO.IN'), hydrus_work);
end

% SELECTOR.IN se escribe desde config
hydrus.write_SELECTOR_IN(conf, fullfile(hydrus_work, 'SELECTOR.IN'));
fprintf('   ✓ Template copiado\n');

%% [7] Estructura de resultados
fprintf('\n[7] Inicializando estructura de resultados...\n');

results = struct();
results.run_id = run_id;
results.conf = conf;
results.start_date = cl.daily.Time(1);
results.end_date = cl.daily.Time(end);
results.n_days = n_days;
results.daily = struct([]);  % Se llenará día a día
%% ========================================================================
%  [8] BUCLE DIARIO PRINCIPAL
%  ========================================================================
fprintf('\n========================================\n');
fprintf('[8] INICIANDO BUCLE DIARIO (%d días)\n', n_days);
fprintf('========================================\n\n');

% Variables de estado FAO-56 (se actualizan día a día)
Dr_prev_mm = 0.0;  % Agotamiento zona radicular inicial [mm]
De_prev_mm = 0.0;  % Agotamiento capa superficial inicial [mm]

% Condiciones iniciales HYDRUS (solo para día 1)
theta_init = [];  % Se calculará en primera iteración
conc_init = [];

% Bandera de éxito global
simulation_ok = true;

for k = 1:n_days
    
    fprintf('\n----------------------------------------\n');
    fprintf('DÍA %d / %d — %s\n', k, n_days, datestr(cl.daily.Time(k)));
    fprintf('----------------------------------------\n');
    
    % Índice en estructura de resultados
    day_idx = k;
    
    %% (A) Parámetros del día k
    Kcb_k = Kcb_day(k);
    Kcmax_k = Kcmax_day(k);
    Zr_k_cm = Zr_day_cm(k);

    %% Riego del día (aquí puedes programar tu estrategia)
    % ESTRATEGIA: Regar cuando Dr > 60% TAW
    Zr_k_m = Zr_k_cm / 100;
    TAW_mm = (conf.fao.theta_fc - conf.fao.theta_wp) * Zr_k_m * 1000;
    
    if Dr_prev_mm > 0.6 * TAW_mm
        Ie_mm = Dr_prev_mm;  % Riego completo
        fprintf('  → RIEGO: %.1f mm (Dr = %.1f mm, 60%% TAW = %.1f mm)\n', ...
            Ie_mm, Dr_prev_mm, 0.6*TAW_mm);
    else
        Ie_mm = 0.0;
    end

    fprintf('  Kcb = %.3f | Kcmax = %.3f | Zr = %.1f cm\n', ...
        Kcb_k, Kcmax_k, Zr_k_cm);

    %% (B) Escribir ATMOSPH.IN
    fprintf('  Escribiendo ATMOSPH.IN...\n');
    
    dir_atmosph = fullfile(hydrus_work, 'ATMOSPH.IN');
    
    [Dr_next_mm, De_next_mm, daily_fao] = hydrus.write_ATMOSPH_IN( ...
        conf, cl, k, Dr_prev_mm, De_prev_mm, ...
        Kcb_k, Kcmax_k, Zr_k_cm, Ie_mm, dir_atmosph);
    
    fprintf('    Dr: %.2f → %.2f mm\n', Dr_prev_mm, Dr_next_mm);
    fprintf('    De: %.2f → %.2f mm\n', De_prev_mm, De_next_mm);
    
    %% (C) Escribir PROFILE.DAT (condiciones iniciales)
    fprintf('  Escribiendo PROFILE.DAT...\n');
    
    dir_profile = fullfile(hydrus_work, 'PROFILE.DAT');
    
    if k == 1
        % Día 1: condiciones iniciales por defecto
        fprintf('    Usando condiciones iniciales por defecto\n');
        hydrus.write_PROFILE_DAT(conf, dir_profile);
    else
        % Día k>1: usar salidas del día anterior
        fprintf('    Usando salidas del día %d\n', k-1);
        
        if isempty(theta_init) || isempty(conc_init)
            error('BUCLE: No hay condiciones iniciales para día %d', k);
        end
        
        hydrus.write_PROFILE_DAT(conf, dir_profile, theta_init, conc_init);
    end
    
    %% (D) Escribir ROOTDIST.IN (distribución de raíces actualizada)
    fprintf('  Escribiendo ROOTDIST.IN...\n');
    
    root_data = struct();
    root_data.z_nodes = linspace(0, -50, 101)';  % Mismo dominio que PROFILE.DAT
    root_data.Zr = -Zr_k_cm;  % Negativo hacia abajo
    
    hydrus.write_ROOTDIST_IN(root_data, hydrus_work);
    
    %% (E) Ejecutar HYDRUS-1D
    fprintf('  Ejecutando HYDRUS-1D...\n');
    
    [ok, status, info_run] = hydrus.run_hydrus(hydrus_work, conf, 'Verbose', false);
    
    if ~ok
        fprintf('  ❌ ERROR en día %d\n', k);
        fprintf('     Status: %d\n', status);
        if isfield(info_run, 'error_lines') && ~isempty(info_run.error_lines)
            fprintf('     Errores detectados:\n');
            for i = 1:min(5, length(info_run.error_lines))
                fprintf('       %s\n', info_run.error_lines{i});
            end
        end
        simulation_ok = false;
        break;  % Detener simulación
    end
    
    fprintf('  ✓ HYDRUS ejecutado correctamente\n');
    
    %% (F) Leer salidas y preparar siguiente día
    fprintf('  Leyendo salidas...\n');
    
    try
        % Leer Profile.out
        prof = hydrus.read_Profile_out(fullfile(hydrus_work, 'Profile.out'));
        
        % Leer Nod_Inf.out y preparar condiciones para día k+1
        [theta_init, conc_init, h_final] = hydrus.prepare_next_day(hydrus_work);
        
        % Leer balance de masa
        balance = hydrus.read_BALANCE_OUT(hydrus_work);
        
        fprintf('  ✓ Salidas leídas correctamente\n');
        
    catch ME
        fprintf('  ❌ ERROR leyendo salidas del día %d:\n', k);
        fprintf('     %s\n', ME.message);
        simulation_ok = false;
        break;
    end
    
    %% (G) Guardar resultados del día
    results.daily(day_idx).k = k;
    results.daily(day_idx).date = cl.daily.Time(k);
    results.daily(day_idx).Kcb = Kcb_k;
    results.daily(day_idx).Kcmax = Kcmax_k;
    results.daily(day_idx).Zr_cm = Zr_k_cm;
    results.daily(day_idx).Ie_mm = Ie_mm;
    results.daily(day_idx).Dr_prev_mm = Dr_prev_mm;
    results.daily(day_idx).De_prev_mm = De_prev_mm;
    results.daily(day_idx).Dr_next_mm = Dr_next_mm;
    results.daily(day_idx).De_next_mm = De_next_mm;
    results.daily(day_idx).fao = daily_fao;
    results.daily(day_idx).ok = ok;
    results.daily(day_idx).status = status;
    
    % Guardar perfiles finales (opcional: solo cada N días para ahorrar memoria)
    if mod(k, 5) == 0 || k == n_days  % Guardar cada 5 días y el último
        results.daily(day_idx).theta_final = theta_init;
        results.daily(day_idx).h_final = h_final;
        results.daily(day_idx).conc_final = conc_init;
    end
    
    % Balance de masa del día
    if ~isempty(balance.time)
        results.daily(day_idx).balance = balance;
    end
    
    %% (H) Copiar outputs del día a carpeta de respaldo (opcional)
    if mod(k, 10) == 0 || k == n_days  % Cada 10 días y el último
        day_backup = fullfile(run_dir, 'daily_outputs', sprintf('day_%03d', k));
        mkdir(day_backup);
        copyfile(fullfile(hydrus_work, 'Nod_Inf.out'), day_backup);
        copyfile(fullfile(hydrus_work, 'BALANCE.OUT'), day_backup);
        fprintf('  ✓ Outputs guardados en daily_outputs/day_%03d\n', k);
    end
    
    %% (I) Actualizar estado para siguiente día
    Dr_prev_mm = Dr_next_mm;
    De_prev_mm = De_next_mm;
    
    fprintf('  ✓ Día %d completado\n', k);
    
end  % Fin del bucle diario
%% [9] Resumen final
fprintf('\n========================================\n');
if simulation_ok
    fprintf('✓ SIMULACIÓN COMPLETADA EXITOSAMENTE\n');
    fprintf('  %d días simulados\n', k);
else
    fprintf('❌ SIMULACIÓN INTERRUMPIDA\n');
    fprintf('  Se completaron %d de %d días\n', k-1, n_days);
end
fprintf('========================================\n\n');

%% [10] Guardar resultados finales
fprintf('[10] Guardando resultados...\n');

results_file = fullfile(run_dir, 'results_complete.mat');
save(results_file, 'results', 'conf', 'cl', 'Kcb_day', 'Kcmax_day', ...
     'Zr_day_cm', 'metaK', 'Eev', '-v7.3');
fprintf('   ✓ Guardado en: results_complete.mat\n');

%% [11] Generar gráficos de resumen
fprintf('\n[11] Generando gráficos de resumen...\n');

plots_dir = fullfile(run_dir, 'plots');

% Extraer series temporales de resultados
n_completed = length(results.daily);
dates = [results.daily.date]';
Dr_series = [results.daily.Dr_next_mm]';
De_series = [results.daily.De_next_mm]';

% Figura 1: Evolución de agotamientos FAO-56
fig1 = figure('Position', [100, 100, 1200, 600]);
subplot(2,1,1);
plot(dates, Dr_series, 'b-', 'LineWidth', 1.5);
ylabel('Dr [mm]');
title('Evolución del agotamiento en zona radicular');
grid on;

subplot(2,1,2);
plot(dates, De_series, 'r-', 'LineWidth', 1.5);
ylabel('De [mm]');
xlabel('Fecha');
title('Evolución del agotamiento en capa superficial');
grid on;

saveas(fig1, fullfile(plots_dir, 'fao_depletion_evolution.png'));
fprintf('   ✓ fao_depletion_evolution.png\n');

% Figura 2: ETc potencial vs actual (si está disponible)
if isfield(results.daily, 'fao')
    ETc_pot = zeros(n_completed, 1);
    ETc_act = zeros(n_completed, 1);
    
    for i = 1:n_completed
        ETc_pot(i) = results.daily(i).fao.ETc_pot_mm;
        ETc_act(i) = results.daily(i).fao.ETc_act_mm;
    end
    
    fig2 = figure('Position', [150, 150, 1200, 600]);
    plot(dates, ETc_pot, 'b-', 'LineWidth', 1.5); hold on;
    plot(dates, ETc_act, 'r-', 'LineWidth', 1.5);
    ylabel('ETc [mm/día]');
    xlabel('Fecha');
    title('Evapotranspiración del cultivo');
    legend('ETc potencial', 'ETc actual');
    grid on;
    
    saveas(fig2, fullfile(plots_dir, 'etc_evolution.png'));
    fprintf('   ✓ etc_evolution.png\n');
end

% Figura 3: Coeficientes de cultivo y raíces
fig3 = figure('Position', [200, 200, 1200, 800]);

subplot(3,1,1);
plot(metaK.t_daily, Kcb_day, 'b-', 'LineWidth', 1.5); hold on;
plot(metaK.t_daily, Kcmax_day, 'r--', 'LineWidth', 1);
ylabel('Coeficiente [-]');
title('Coeficientes de cultivo');
legend('Kcb', 'Kcmax');
grid on;

subplot(3,1,2);
plot(metaK.t_daily, Zr_day_cm, 'g-', 'LineWidth', 1.5);
ylabel('Profundidad [cm]');
title('Profundidad de raíces');
set(gca, 'YDir', 'reverse');
grid on;

subplot(3,1,3);
plot(metaK.t_daily, h_day*100, 'm-', 'LineWidth', 1.5);
ylabel('Altura [cm]');
xlabel('Fecha');
title('Altura del cultivo');
grid on;

saveas(fig3, fullfile(plots_dir, 'crop_parameters.png'));
fprintf('   ✓ crop_parameters.png\n');

%% [12] Crear README
fprintf('\n[12] Creando documentación...\n');

readme_file = fullfile(run_dir, 'README.txt');
fid = fopen(readme_file, 'w');
fprintf(fid, '==========================================\n');
fprintf(fid, 'SIMULACIÓN DE RIEGO - RESULTADOS\n');
fprintf(fid, '==========================================\n\n');
fprintf(fid, 'ID: %s\n', run_id);
fprintf(fid, 'Fecha ejecución: %s\n\n', datestr(now));
fprintf(fid, 'CONFIGURACIÓN:\n');
fprintf(fid, '--------------\n');
fprintf(fid, 'Ubicación: %s\n', conf.cultivo.ubicacion);
fprintf(fid, 'Cultivo: %s\n', conf.cultivo.nombre);
fprintf(fid, 'Periodo: %s → %s\n', datestr(dates(1)), datestr(dates(end)));
fprintf(fid, 'Días simulados: %d\n', n_completed);
fprintf(fid, 'Estado: %s\n\n', ternary(simulation_ok, 'COMPLETADO', 'INTERRUMPIDO'));
fprintf(fid, 'ARCHIVOS:\n');
fprintf(fid, '---------\n');
fprintf(fid, 'results_complete.mat  - Resultados completos\n');
fprintf(fid, 'plots/                - Gráficos de resumen\n');
fprintf(fid, 'daily_outputs/        - Outputs HYDRUS respaldados\n');
fprintf(fid, 'config_used/          - Configuración usada\n');
fclose(fid);

fprintf('   ✓ README.txt creado\n');

fprintf('\n>>> SIMULACIÓN FINALIZADA <<<\n');
fprintf('Resultados en: %s\n\n', run_dir);

%% Función auxiliar
function str = ternary(condition, true_val, false_val)
    if condition
        str = true_val;
    else
        str = false_val;
    end
end