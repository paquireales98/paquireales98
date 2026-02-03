% Parámetros
tau = 1;           % constante de tiempo
Rmax = 40;        % Valor máximo de R
ADT = 30;          % Valor de ADT
Zr = 0.5;          % Valor de Zr
Rk = linspace(0, 40, 500);
r = 1;

% Calcula la función para cada valor de Rk
deltaR = tau * (Rmax - ADT) .* ...
    (exp(r.*(Rk - ADT)./(1000 * Zr)) - 1) ./ ...
    (exp(r.*(Rmax - ADT)./(1000 * Zr)) - 1);

% Gráfica
figure;
plot(Rk, deltaR, 'LineWidth', 2);
xlabel('R(k)');
ylabel('\Delta R');
title('Gráfica de la función \Delta R');
grid on;