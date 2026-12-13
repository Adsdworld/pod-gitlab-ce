import {
  initNewProjectCreation,
  initNewProjectUrlSelect,
  initDeploymentTargetSelect,
} from '~/projects/new';
import initReadmeCheckboxToggle from '~/projects/project_readme_checkbox';
import initProjectVisibilitySelector from '~/projects/project_visibility';

initProjectVisibilitySelector();
initReadmeCheckboxToggle();
initNewProjectCreation();
initNewProjectUrlSelect();
initDeploymentTargetSelect();

document.addEventListener('change', ({ target }) => {
  if (target.matches('.js-agent-fleet-subgroup-toggle')) {
    document.querySelector('.js-agent-fleet-subgroup').classList.toggle('hidden', !target.checked);
  }
});
