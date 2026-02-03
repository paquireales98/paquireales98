

%% 1. Definición de Parámetros
R_RAW = 30;           % Valor de referencia (umbral)
R_max = 50;           % Rango máximo para graficar
R = linspace(0, R_max, 500); % Vector de contenido de agua

%% 2. Función Original (A trozos)
% Definición: Si R < R_RAW, crece linealmente. Si no, vale 1.
Ks_original = R ./ R_RAW;
Ks_original(Ks_original > 1) = 1;

%% 3. Función Exponencial (Tipo Condensador)
% La que tenías anteriormente
Ks_RAW_exp = 0.95;
alpha = -log(1-Ks_RAW_exp)/R_RAW;
Ks_continua_exp = 1 - exp(-alpha .* R);

%% 4. NUEVA: Función Sigmoide Algebraica (Recomendada para MPC)
% Fórmula: y = x / (1 + x^n)^(1/n)  donde x normalizada = R / R_RAW
% Esta función imita la forma "recta y codo" mucho mejor que la exponencial.
n = 10; % AJUSTE: Sube n (ej. 10) para una esquina más dura, baja n (ej. 2) para más curva.
       % n=5 es un buen balance para que el optimizador no sufra con la derivada.
       
x_norm = R ./ R_RAW;
Ks_algebraica = x_norm ./ (1 + x_norm.^n).^(1/n);

%% 5. Graficar y Comparar
figure('Color', 'w', 'Position', [100, 100, 900, 600]);

% Gráfica Original
plot(R, Ks_original, 'b--', 'LineWidth', 1.5); hold on;

% Gráfica Exponencial (Anterior)
plot(R, Ks_continua_exp, 'r-', 'LineWidth', 1.5);

% Gráfica Algebraica (Nueva)
plot(R, Ks_algebraica, 'k-', 'LineWidth', 2.5); % Más gruesa para destacar

% Decoración de la gráfica
grid on;
xlabel('Reserva de agua (R)');
ylabel('Coeficiente de estrés hídrico (K_s)');
title('Comparación de Modelos de K_s para Control Predictivo');

legend({'Original (A trozos)', ...
        ['Exponencial (Condensador)'], ...
        ['Sigmoide Algebraica (n=' num2str(n) ') - RECOMENDADA']}, ...
       'Location', 'southeast');

ylim([0 1.1]);

% Dibujar línea vertical en R_RAW para referencia
xline(R_RAW, 'k:', 'Label', 'R_{RAW}', 'LabelVerticalAlignment', 'bottom');

% Añadir las ecuaciones en el gráfico
text(R_RAW*0.1, 0.85, 'Original: $K_s = \min(1, \frac{R}{R_{RAW}})$', 'Interpreter', 'latex', 'Color', 'b', 'FontSize', 11);
text(R_RAW*0.1, 0.75, 'Exponencial: $K_s = 1 - e^{-\alpha R}$', 'Interpreter', 'latex', 'Color', 'r', 'FontSize', 11);
text(R_RAW*0.1, 0.65, ['Algebraica: $K_s = \frac{x}{(1+x^n)^{1/n}}$'], 'Interpreter', 'latex', 'Color', 'k', 'FontSize', 12, 'FontWeight', 'bold');