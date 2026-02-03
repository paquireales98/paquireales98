%% [11] Generar gráficos de resumen
fprintf('\n[11] Generando gráficos de resumen...\n');

plots_dir = fullfile(run_dir, 'plots');

% Extraer series temporales de resultados
n_completed = length(results.daily);
dates = [results.daily.date]';
Dr_series = [results.daily.Dr_next_mm]';
De_series = [results.daily.De_next_mm]';

% Calcular TAW y RAW para cada día (varían con Zr)
Zr_series_m = [results.daily.Zr_cm]' / 100;  % cm -> m
TAW_series = (conf.fao.theta_fc - conf.fao.theta_wp) * Zr_series_m * 1000;  % mm
RAW_series = conf.fao.p_base * TAW_series;  % mm

% TEW y REW son constantes (no dependen de Zr)
TEW_mm = conf.fao.TEW_mm;
REW_mm = conf.fao.REW_mm;

% Figura 1: Evolución de agotamientos FAO-56 con líneas de referencia
fig1 = figure('Position', [100, 100, 1200, 800]);

% Subplot 1: Agotamiento zona radicular (Dr)
subplot(2,1,1);
hold on;

% Áreas sombreadas para interpretación visual
fill([dates(1); dates(end); dates(end); dates(1)], ...
     [0; 0; RAW_series(end); RAW_series(1)], ...
     [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
     'DisplayName', '');  % Sin leyenda
text(dates(round(end/2)), RAW_series(round(end/2))/2, 'Sin estrés', ...
     'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0 0.5 0]);

fill([dates(1); dates(end); dates(end); dates(1)], ...
     [RAW_series(1); RAW_series(end); TAW_series(end); TAW_series(1)], ...
     [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
     'DisplayName', '');  % Sin leyenda
text(dates(round(end/2)), (RAW_series(round(end/2)) + TAW_series(round(end/2)))/2, ...
     'Estrés moderado', 'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0.6 0.4 0]);

% Líneas de referencia (guardar handles para ordenar leyenda)
h1 = plot(dates, TAW_series, 'r--', 'LineWidth', 1.5, ...
          'DisplayName', 'TAW (agua total disponible)');
h2 = plot(dates, RAW_series, 'g--', 'LineWidth', 1.5, ...
          'DisplayName', 'RAW (agua fácilmente disponible)');

% Serie de agotamiento Dr
h3 = plot(dates, Dr_series, 'b-', 'LineWidth', 2, ...
          'DisplayName', 'Dr (agotamiento real)');

ylabel('Agotamiento [mm]');
title('Evolución del agotamiento en zona radicular (Dr)');

% Leyenda en orden correcto (de arriba hacia abajo en el gráfico)
legend([h1, h2, h3], 'Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

% Subplot 2: Agotamiento capa superficial (De)
subplot(2,1,2);
hold on;

% Áreas sombreadas
fill([dates(1); dates(end); dates(end); dates(1)], ...
     [0; 0; REW_mm; REW_mm], ...
     [0.8 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
     'DisplayName', '');  % Sin leyenda
text(dates(round(end/2)), REW_mm/2, 'Evaporación alta', ...
     'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0 0.5 0]);

fill([dates(1); dates(end); dates(end); dates(1)], ...
     [REW_mm; REW_mm; TEW_mm; TEW_mm], ...
     [1.0 1.0 0.8], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
     'DisplayName', '');  % Sin leyenda
text(dates(round(end/2)), (REW_mm + TEW_mm)/2, 'Evaporación reducida', ...
     'HorizontalAlignment', 'center', 'FontSize', 10, 'Color', [0.6 0.4 0]);

% Líneas de referencia (guardar handles para ordenar leyenda)
h4 = plot(dates, ones(size(dates))*TEW_mm, 'r--', 'LineWidth', 1.5, ...
          'DisplayName', 'TEW (agua total evaporable)');
h5 = plot(dates, ones(size(dates))*REW_mm, 'g--', 'LineWidth', 1.5, ...
          'DisplayName', 'REW (agua fácilmente evaporable)');

% Serie de agotamiento De
h6 = plot(dates, De_series, 'b-', 'LineWidth', 2, ...
          'DisplayName', 'De (agotamiento real)');

ylabel('Agotamiento [mm]');
xlabel('Fecha');
title('Evolución del agotamiento en capa superficial (De)');

% Leyenda en orden correcto (de arriba hacia abajo en el gráfico)
legend([h4, h5, h6], 'Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

saveas(fig1, fullfile(plots_dir, 'fao_depletion_evolution.png'));
fprintf('   ✓ fao_depletion_evolution.png (con TAW, RAW, TEW, REW)\n');

% Figura 2: Componentes de evapotranspiración
fprintf('   Generando gráfico de componentes ET...\n');

% Extraer datos de ET desde results.daily.fao
ET0_series = zeros(n_completed, 1);
E_pot_series = zeros(n_completed, 1);
T_pot_series = zeros(n_completed, 1);
ETc_pot_series = zeros(n_completed, 1);

for i = 1:n_completed
    if isfield(results.daily(i), 'fao') && ~isempty(results.daily(i).fao)
        ET0_series(i) = results.daily(i).fao.ET0_mm;
        E_pot_series(i) = results.daily(i).fao.E_pot_mm;
        T_pot_series(i) = results.daily(i).fao.T_pot_mm;
        ETc_pot_series(i) = E_pot_series(i) + T_pot_series(i);
    end
end

fig2 = figure('Position', [150, 150, 1400, 700]);

% Subplot 1: Componentes individuales
subplot(2,1,1);
hold on;
plot(dates, ET0_series, 'k-', 'LineWidth', 1.5, 'DisplayName', 'ET_0 (referencia)');
plot(dates, E_pot_series, 'b-', 'LineWidth', 1.5, 'DisplayName', 'E_{pot} (evaporación potencial)');
plot(dates, T_pot_series, 'g-', 'LineWidth', 1.5, 'DisplayName', 'T_{pot} (transpiración potencial)');
plot(dates, ETc_pot_series, 'r-', 'LineWidth', 2, 'DisplayName', 'ETc_{pot} = E_{pot} + T_{pot}');
ylabel('ET [mm/día]');
title('Componentes de evapotranspiración');
legend('Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

% Subplot 2: Comparación ET0 vs ETc_pot con área sombreada
subplot(2,1,2);
hold on;

% Crear área sombreada entre ET0 y ETc_pot
h1 = fill([dates; flipud(dates)], ...
          [ET0_series; flipud(ETc_pot_series)], ...
          [0.8 0.9 1.0], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
          'DisplayName', 'Diferencia ET_0 - ETc_{pot}');

% Líneas principales
h2 = plot(dates, ET0_series, 'k-', 'LineWidth', 2, 'DisplayName', 'ET_0 (referencia)');
h3 = plot(dates, ETc_pot_series, 'r-', 'LineWidth', 2, 'DisplayName', 'ETc_{pot} (demanda del cultivo)');

% Calcular y mostrar estadísticas
ET0_mean = mean(ET0_series);
ETc_mean = mean(ETc_pot_series);
Kc_mean = ETc_mean / ET0_mean;

% Línea de valor medio
plot([dates(1), dates(end)], [ETc_mean, ETc_mean], 'r--', 'LineWidth', 1, ...
     'HandleVisibility', 'off');
text(dates(round(end*0.95)), ETc_mean, sprintf('Media ETc = %.2f mm/d', ETc_mean), ...
     'VerticalAlignment', 'bottom', 'HorizontalAlignment', 'right', ...
     'BackgroundColor', 'white', 'EdgeColor', 'red', 'FontSize', 9);

ylabel('ET [mm/día]');
xlabel('Fecha');
title(sprintf('Evapotranspiración: ET_0 vs ETc_{pot} (K_c medio = %.2f)', Kc_mean));
legend([h2, h3, h1], 'Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

saveas(fig2, fullfile(plots_dir, 'et_components.png'));
fprintf('   ✓ et_components.png (ET_0, E_pot, T_pot, ETc_pot)\n');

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
%set(gca, 'YDir', 'reverse');
grid on;

subplot(3,1,3);
plot(metaK.t_daily, h_day*100, 'm-', 'LineWidth', 1.5);
ylabel('Altura [cm]');
xlabel('Fecha');
title('Altura del cultivo');
grid on;

saveas(fig3, fullfile(plots_dir, 'crop_parameters.png'));
fprintf('   ✓ crop_parameters.png\n');

% Figura 4: Contenido volumétrico de agua en diferentes profundidades
fprintf('   Generando gráfico de θ(t) por profundidades...\n');

% Profundidades de interés [cm] - PUEDES MODIFICAR ESTAS
z_depths_cm = [1, 5, 10, 15, 20];  % ← Cambiar aquí para otras profundidades

% Extraer solo días donde se guardó theta_final
dates_saved = datetime.empty(0,1);  % ← FIX: Inicializar como datetime vacío
theta_matrix = [];  % Cada columna será θ(z) de un día
z_profile_cm = [];

for i = 1:n_completed
    if isfield(results.daily(i), 'theta_final') && ~isempty(results.daily(i).theta_final)
        dates_saved(end+1) = results.daily(i).date;
        theta_matrix(:, end+1) = results.daily(i).theta_final;
        
        % Obtener profundidades (solo necesitamos hacerlo una vez)
        if isempty(z_profile_cm)
            % Asumir dominio de PROFILE.DAT: 0 a -50 cm, 101 nodos
            z_profile_cm = linspace(0, -50, 101)';
        end
    end
end

if isempty(theta_matrix)
    warning('No hay perfiles θ guardados. Saltando gráfico de θ(t).');
else
    % Interpolar θ a las profundidades de interés
    theta_at_depths = zeros(length(z_depths_cm), size(theta_matrix, 2));
    
    for j = 1:size(theta_matrix, 2)
        theta_at_depths(:, j) = interp1(z_profile_cm, theta_matrix(:, j), ...
                                         -z_depths_cm, 'linear', 'extrap');
    end
    
    % Crear figura
    fig4 = figure('Position', [250, 250, 1400, 700]);
    hold on;
    
    % Líneas de referencia θ_FC y θ_WP
    h_fc = plot([dates_saved(1), dates_saved(end)], ...
                [conf.fao.theta_fc, conf.fao.theta_fc], ...
                'k--', 'LineWidth', 2, 'DisplayName', '\theta_{FC}');
    h_wp = plot([dates_saved(1), dates_saved(end)], ...
                [conf.fao.theta_wp, conf.fao.theta_wp], ...
                'k:', 'LineWidth', 2, 'DisplayName', '\theta_{WP}');
    
    % Graficar θ(t) para cada profundidad
    colors = lines(length(z_depths_cm));  % Colores automáticos
    handles = [];
    
    for i = 1:length(z_depths_cm)
        h = plot(dates_saved, theta_at_depths(i, :), '-o', ...
                 'LineWidth', 1.5, 'Color', colors(i, :), 'MarkerSize', 4, ...
                 'DisplayName', sprintf('z = %.0f cm', z_depths_cm(i)));
        handles(end+1) = h;
    end
    
    ylabel('\theta [m³/m³]');
    xlabel('Fecha');
    title('Evolución del contenido volumétrico de agua a diferentes profundidades');
    legend([h_fc, h_wp, handles], 'Location', 'best');
    grid on;
    xlim([dates_saved(1), dates_saved(end)]);
    ylim([max(0, conf.fao.theta_wp - 0.02), conf.soil.theta_s + 0.05]);
    hold off;
    
    saveas(fig4, fullfile(plots_dir, 'theta_evolution.png'));
    fprintf('   ✓ theta_evolution.png (θ a %d profundidades)\n', length(z_depths_cm));
end

% Figura 5: Perfiles θ(z) en días seleccionados
fprintf('   Generando perfiles θ(z) en días clave...\n');

if ~isempty(theta_matrix)
    % Seleccionar días representativos: inicio, 25%, 50%, 75%, final
    n_saved = size(theta_matrix, 2);
    idx_days = unique(round([1, n_saved*0.25, n_saved*0.5, n_saved*0.75, n_saved]));
    
    fig5 = figure('Position', [300, 300, 800, 700]);
    hold on;
    
    % Líneas de referencia verticales
    plot([conf.fao.theta_wp, conf.fao.theta_wp], [z_profile_cm(end), z_profile_cm(1)], ...
         'k:', 'LineWidth', 2, 'DisplayName', '\theta_{WP}');
    plot([conf.fao.theta_fc, conf.fao.theta_fc], [z_profile_cm(end), z_profile_cm(1)], ...
         'k--', 'LineWidth', 2, 'DisplayName', '\theta_{FC}');
    
    % Graficar perfiles de días seleccionados
    colors = lines(length(idx_days));
    for i = 1:length(idx_days)
        idx = idx_days(i);
        plot(theta_matrix(:, idx), z_profile_cm, '-o', ...
             'LineWidth', 1.5, 'Color', colors(i, :), 'MarkerSize', 3, ...
             'DisplayName', sprintf('Día %d (%s)', idx, datestr(dates_saved(idx), 'dd-mmm')));
    end
    
    % Sombrear zona radicular máxima
    Zr_max_cm = max([results.daily.Zr_cm]);
    fill([0, conf.fao.theta_fc + 0.1, conf.fao.theta_fc + 0.1, 0], ...
         [0, 0, -Zr_max_cm, -Zr_max_cm], ...
         [0.9 0.9 1.0], 'EdgeColor', 'none', 'FaceAlpha', 0.3, ...
         'DisplayName', 'Zona radicular');
    
    xlabel('\theta [m³/m³]');
    ylabel('Profundidad [cm]');
    title('Perfiles de contenido volumétrico de agua en días clave');
    legend('Location', 'best');
    grid on;
    set(gca, 'YDir', 'reverse');
    xlim([max(0, conf.fao.theta_wp - 0.02), conf.soil.theta_s + 0.05]);
    ylim([z_profile_cm(end), z_profile_cm(1)]);
    hold off;
    
    saveas(fig5, fullfile(plots_dir, 'theta_profiles.png'));
    fprintf('   ✓ theta_profiles.png (perfiles en %d días)\n', length(idx_days));
end

% Figura 6: Precipitación y Riego
fprintf('   Generando gráfico de precipitación y riego...\n');

% Extraer series de precipitación y riego
P_series = zeros(n_completed, 1);
Ie_series = zeros(n_completed, 1);

for i = 1:n_completed
    if isfield(results.daily(i), 'fao') && ~isempty(results.daily(i).fao)
        P_series(i) = results.daily(i).fao.P_mm;
    end
    Ie_series(i) = results.daily(i).Ie_mm;
end

% Calcular estadísticas
total_P = sum(P_series);
total_Ie = sum(Ie_series);
n_eventos_P = sum(P_series > 0);
n_eventos_Ie = sum(Ie_series > 0);

fig6 = figure('Position', [350, 350, 1400, 700]);

% Subplot 1: Series temporales como barras apiladas
subplot(2,1,1);
hold on;

% Gráfico de barras apiladas (riego en azul, precipitación en cyan)
h1 = bar(dates, Ie_series, 'FaceColor', [0.2 0.5 1.0], 'EdgeColor', 'none', ...
         'DisplayName', sprintf('Riego (%d eventos, %.1f mm total)', n_eventos_Ie, total_Ie));
h2 = bar(dates, P_series, 'FaceColor', [0.4 0.8 1.0], 'EdgeColor', 'none', ...
         'DisplayName', sprintf('Precipitación (%d eventos, %.1f mm total)', n_eventos_P, total_P));

ylabel('Lámina de agua [mm]');
title(sprintf('Entradas de agua: Precipitación + Riego (Total = %.1f mm)', total_P + total_Ie));
legend('Location', 'best');
grid on;
xlim([dates(1), dates(end)]);
hold off;

% Subplot 2: Acumulados
subplot(2,1,2);
hold on;

% Calcular acumulados
P_acum = cumsum(P_series);
Ie_acum = cumsum(Ie_series);
total_acum = P_acum + Ie_acum;

% Graficar acumulados como áreas apiladas
h1 = area(dates, Ie_acum, 'FaceColor', [0.2 0.5 1.0], 'EdgeColor', 'none', ...
          'FaceAlpha', 0.6, 'DisplayName', 'Riego acumulado');
h2 = area(dates, total_acum, 'FaceColor', [0.4 0.8 1.0], 'EdgeColor', 'none', ...
          'FaceAlpha', 0.6, 'DisplayName', 'Precipitación acumulada');

% Líneas de contorno
plot(dates, Ie_acum, 'b-', 'LineWidth', 1.5, 'HandleVisibility', 'off');
plot(dates, total_acum, 'c-', 'LineWidth', 1.5, 'HandleVisibility', 'off');

ylabel('Lámina acumulada [mm]');
xlabel('Fecha');
title('Entradas de agua acumuladas');
legend('Location', 'northwest');
grid on;
xlim([dates(1), dates(end)]);
hold off;

saveas(fig6, fullfile(plots_dir, 'water_inputs.png'));
fprintf('   ✓ water_inputs.png (precipitación + riego)\n');
